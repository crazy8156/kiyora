import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/supabase.dart';
import '../theme/washi_theme.dart';
import 'models.dart';
import 'repository.dart';

DateTime get today => DateUtils.dateOnly(DateTime.now());

final monthProvider = StateProvider<DateTime>((_) => DateTime(today.year, today.month));
final selectedDayProvider = StateProvider<DateTime>((_) => today);

final calendarsProvider = FutureProvider<List<CalendarBook>>((ref) => ref.watch(repoProvider).myCalendars());

/// 使用者選的日曆本 id；null 或已不存在時用第一本（私人）。
final currentCalendarIdProvider = StateProvider<String?>((_) => null);

final currentCalendarProvider = Provider<CalendarBook?>((ref) {
  final list = ref.watch(calendarsProvider).valueOrNull ?? const [];
  if (list.isEmpty) return null;
  final id = ref.watch(currentCalendarIdProvider);
  return list.where((c) => c.id == id).firstOrNull ?? list.first;
});

final occurrencesProvider = FutureProvider<List<Occurrence>>((ref) async {
  final cal = ref.watch(currentCalendarProvider);
  if (cal == null) return const [];
  return ref.watch(repoProvider).occurrencesInMonth(cal.id, ref.watch(monthProvider));
});

final holidaysProvider = FutureProvider<List<Holiday>>((ref) {
  final m = ref.watch(monthProvider);
  return ref.watch(repoProvider).holidays(
        DateTime(m.year, m.month, 1).subtract(const Duration(days: 7)),
        DateTime(m.year, m.month + 1, 1).add(const Duration(days: 14)),
      );
});

final membersProvider = FutureProvider.family<List<Member>, String>(
  (ref, calendarId) => ref.watch(repoProvider).members(calendarId),
);

/// 成員顏色：依加入順序輪流取色，同一本日曆裡每個人固定一個顏色。
final memberColorsProvider = Provider.family<Map<String, (Color, Color)>, String>((ref, calendarId) {
  final members = ref.watch(membersProvider(calendarId)).valueOrNull ?? const [];
  return {
    for (var i = 0; i < members.length; i++) members[i].userId: Washi.members[i % Washi.members.length],
  };
});

(Color, Color) colorFor(Map<String, (Color, Color)> colors, String? userId) =>
    colors[userId] ?? Washi.members.first;

/// 前景時訂閱目前日曆本的變更；收到通知不直接用內容，一律重新拉取，讓資料只有一個來源。
final realtimeProvider = Provider.autoDispose.family<void, String>((ref, calendarId) {
  void refresh(_) {
    ref.invalidate(occurrencesProvider);
    ref.invalidate(membersProvider(calendarId));
  }

  final filter = PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'calendar_id', value: calendarId);
  final channel = supa.channel('calendar:$calendarId')
    ..onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'events', filter: filter, callback: refresh)
    ..onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'event_exceptions', filter: filter, callback: refresh)
    ..onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'calendar_members', filter: filter, callback: (p) {
      refresh(p);
      ref.invalidate(calendarsProvider); // 自己的角色可能被改、或被移出
    })
    ..subscribe();

  ref.onDispose(() => supa.removeChannel(channel));
});

/// 改完資料後一起刷新
void refreshCalendarData(WidgetRef ref) {
  ref.invalidate(occurrencesProvider);
  ref.invalidate(calendarsProvider);
}
