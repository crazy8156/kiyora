import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/supabase.dart';

/// 欄位名稱依規格文件；收到 clearday_schema.sql 後要再對一次。
class CalendarBook {
  CalendarBook({required this.id, required this.name, required this.color});
  final String id;
  final String name;
  final String? color;

  factory CalendarBook.fromRow(Map<String, dynamic> r) =>
      CalendarBook(id: r['id'] as String, name: r['name'] as String, color: r['color'] as String?);
}

class CalEvent {
  CalEvent({
    required this.id,
    required this.title,
    required this.day,
    this.start,
    this.end,
    this.allDay = false,
    this.createdBy,
  });
  final String id;
  final String title;
  final DateTime day; // 顯示在哪一天（本地時間的日期）
  final DateTime? start;
  final DateTime? end;
  final bool allDay;
  final String? createdBy;

  /// 一般行程用 start_at/end_at；全天行程用 start_date/end_date（含當天）。
  /// 跨日行程在 V1 先只顯示在第一天；重複行程（rrule）之後由本機展開。
  factory CalEvent.fromRow(Map<String, dynamic> r) {
    final startAt = r['start_at'] as String?;
    if (startAt != null) {
      final s = DateTime.parse(startAt).toLocal();
      final e = r['end_at'] == null ? null : DateTime.parse(r['end_at'] as String).toLocal();
      return CalEvent(
        id: r['id'] as String,
        title: r['title'] as String,
        day: DateTime(s.year, s.month, s.day),
        start: s,
        end: e,
        createdBy: r['created_by'] as String?,
      );
    }
    final d = DateTime.parse(r['start_date'] as String);
    return CalEvent(
      id: r['id'] as String,
      title: r['title'] as String,
      day: d,
      allDay: true,
      createdBy: r['created_by'] as String?,
    );
  }
}

class Holiday {
  Holiday(this.date, this.name, this.isOff);
  final DateTime date;
  final String name;
  final bool isOff;
}

class CalendarRepository {
  Future<List<CalendarBook>> myCalendars() async {
    final rows = await supa
        .from('calendars')
        .select('id, name, color')
        .isFilter('deleted_at', null)
        .order('created_at');
    return rows.map(CalendarBook.fromRow).toList();
  }

  Future<List<CalEvent>> eventsInMonth(String calendarId, DateTime month) async {
    final from = DateTime(month.year, month.month, 1);
    final to = DateTime(month.year, month.month + 1, 1);
    final fromIso = from.toUtc().toIso8601String();
    final toIso = to.toUtc().toIso8601String();
    final fromDate = _date(from);
    final toDate = _date(to);

    final rows = await supa
        .from('events')
        .select('id, title, start_at, end_at, start_date, end_date, rrule, created_by')
        .eq('calendar_id', calendarId)
        .isFilter('deleted_at', null)
        .isFilter('rrule', null) // TODO: 重複行程本機展開
        .or('and(start_at.gte.$fromIso,start_at.lt.$toIso),'
            'and(start_date.gte.$fromDate,start_date.lt.$toDate)');
    return rows.map(CalEvent.fromRow).toList();
  }

  Future<List<Holiday>> holidaysInMonth(DateTime month) async {
    final from = _date(DateTime(month.year, month.month, 1));
    final to = _date(DateTime(month.year, month.month + 1, 1));
    final rows = await supa
        .from('holidays')
        .select('date, name, is_holiday')
        .eq('pack', 'TW')
        .gte('date', from)
        .lt('date', to);
    return rows
        .map((r) => Holiday(DateTime.parse(r['date'] as String), r['name'] as String, r['is_holiday'] as bool))
        .toList();
  }

  Future<String> createEvent({
    required String calendarId,
    required String title,
    required DateTime start,
    required DateTime end,
  }) async {
    final row = await supa
        .from('events')
        .insert({
          'calendar_id': calendarId,
          'title': title,
          'start_at': start.toUtc().toIso8601String(),
          'end_at': end.toUtc().toIso8601String(),
        })
        .select('id')
        .single();
    return row['id'] as String;
  }

  static String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

final calendarRepoProvider = Provider((_) => CalendarRepository());
