import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/supabase.dart';
import 'models.dart';
import 'recurrence.dart';

String _date(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// 新增或編輯表單送出的內容。
class EventDraft {
  EventDraft({
    required this.title,
    required this.allDay,
    required this.start,
    required this.end,
    this.location,
    this.notes,
    this.repeat = Repeat.none,
  });

  final String title;
  final bool allDay;
  final DateTime start;
  final DateTime end;
  final String? location;
  final String? notes;
  final Repeat repeat;

  /// 轉成資料庫欄位（update_event 只送有改的欄位，由呼叫端比對）。
  Map<String, dynamic> toColumns() => {
        'title': title,
        'location': (location?.trim().isEmpty ?? true) ? null : location!.trim(),
        'notes': (notes?.trim().isEmpty ?? true) ? null : notes!.trim(),
        'start_at': allDay ? null : start.toUtc().toIso8601String(),
        'end_at': allDay ? null : end.toUtc().toIso8601String(),
        'start_date': allDay ? _date(start) : null,
        'end_date': allDay ? _date(end) : null,
        'rrule': repeat.rrule,
      };

  static Map<String, dynamic> columnsOf(EventRow e) => {
        'title': e.title,
        'location': e.location,
        'notes': e.notes,
        'start_at': e.startAt?.toUtc().toIso8601String(),
        'end_at': e.endAt?.toUtc().toIso8601String(),
        'start_date': e.startDate == null ? null : _date(e.startDate!),
        'end_date': e.endDate == null ? null : _date(e.endDate!),
        'rrule': e.rrule,
      };

  /// 只留下跟原本不同的欄位。時間比對用同一個瞬間，避免時區字串格式不同被當成有改。
  Map<String, dynamic> diff(EventRow original) {
    final before = columnsOf(original);
    final after = toColumns();
    final changes = <String, dynamic>{};
    for (final k in after.keys) {
      final a = after[k];
      final b = before[k];
      final same = (k == 'start_at' || k == 'end_at')
          ? (a == null && b == null) ||
              (a != null && b != null && DateTime.parse(a as String).isAtSameMomentAs(DateTime.parse(b as String)))
          : a == b;
      if (!same) changes[k] = a;
    }
    return changes;
  }
}

class Repository {
  String get _uid => supa.auth.currentUser!.id;

  // ───── 日曆本 ─────
  Future<List<CalendarBook>> myCalendars() async {
    final rows = await supa
        .from('calendar_members')
        .select('role, calendars!inner(id, name, color, is_private, created_at, deleted_at)')
        .eq('user_id', _uid)
        .isFilter('calendars.deleted_at', null);
    final list = rows.map((r) {
      final c = Map<String, dynamic>.from(r['calendars'] as Map);
      return (
        CalendarBook(
          id: c['id'] as String,
          name: c['name'] as String,
          color: c['color'] as String?,
          isPrivate: c['is_private'] == true,
          myRole: roleFrom(r['role'] as String?),
        ),
        c['created_at'] as String,
      );
    }).toList()
      // 私人日曆排第一，其他依建立時間
      ..sort((a, b) {
        if (a.$1.isPrivate != b.$1.isPrivate) return a.$1.isPrivate ? -1 : 1;
        return a.$2.compareTo(b.$2);
      });
    return list.map((e) => e.$1).toList();
  }

  /// 回傳新日曆本 id；超過上限回傳 null。
  Future<String?> createCalendar(String name) async {
    final res = Map<String, dynamic>.from(
      await supa.rpc('create_calendar', params: {'p_name': name}) as Map,
    );
    if (res['status'] != 'ok') return null;
    return (res['calendar'] as Map)['id'] as String;
  }

  Future<void> renameCalendar(String id, String name) =>
      supa.from('calendars').update({'name': name}).eq('id', id);

  /// left / transferred / deleted
  Future<String> leaveCalendar(String id, {String? successor}) async {
    final res = Map<String, dynamic>.from(
      await supa.rpc('leave_calendar', params: {'p_calendar_id': id, 'p_successor': successor}) as Map,
    );
    return res['status'] as String;
  }

  // ───── 成員 ─────
  Future<List<Member>> members(String calendarId) async {
    final res = await supa.rpc('list_members', params: {'p_calendar_id': calendarId}) as List;
    return res.map((j) => Member.fromJson(Map<String, dynamic>.from(j as Map))).toList();
  }

  Future<void> setRole(String calendarId, String userId, Role role) =>
      supa.rpc('set_member_role', params: {'p_calendar_id': calendarId, 'p_user_id': userId, 'p_role': role.name});

  Future<void> removeMember(String calendarId, String userId) =>
      supa.from('calendar_members').delete().eq('calendar_id', calendarId).eq('user_id', userId);

  // ───── 邀請 ─────
  Future<Invitation?> activeInvitation(String calendarId, Role role) async {
    final rows = await supa
        .from('calendar_invitations')
        .select()
        .eq('calendar_id', calendarId)
        .eq('role', role.name)
        .isFilter('revoked_at', null)
        .gt('expires_at', DateTime.now().toUtc().toIso8601String())
        .order('created_at', ascending: false)
        .limit(5);
    for (final r in rows) {
      final inv = Invitation.fromJson(r);
      if (inv.remaining > 0) return inv;
    }
    return null;
  }

  Future<Invitation> createInvitation(String calendarId, Role role) async {
    final row = await supa
        .from('calendar_invitations')
        .insert({'calendar_id': calendarId, 'role': role.name})
        .select()
        .single();
    return Invitation.fromJson(row);
  }

  Future<void> revokeInvitation(String id) => supa
      .from('calendar_invitations')
      .update({'revoked_at': DateTime.now().toUtc().toIso8601String()}).eq('id', id);

  /// ok / invalid / limit_reached，ok 時附 calendar_id
  Future<Map<String, dynamic>> acceptInvitation(String token) async =>
      Map<String, dynamic>.from(await supa.rpc('accept_invitation', params: {'p_token': token}) as Map);

  // ───── 行程 ─────
  Future<List<Occurrence>> occurrencesInMonth(String calendarId, DateTime month) async {
    final from = DateTime(month.year, month.month, 1);
    final to = DateTime(month.year, month.month + 1, 1);
    // 月曆格子前後會露出上下個月的幾天，多抓一週
    final viewFrom = from.subtract(const Duration(days: 7));
    final viewTo = to.add(const Duration(days: 14));

    final single = await supa
        .from('events')
        .select()
        .eq('calendar_id', calendarId)
        .isFilter('deleted_at', null)
        .isFilter('rrule', null)
        .or('and(start_at.lt.${viewTo.toUtc().toIso8601String()},end_at.gte.${viewFrom.toUtc().toIso8601String()}),'
            'and(start_date.lt.${_date(viewTo)},end_date.gte.${_date(viewFrom)})');

    final recurring = await supa
        .from('events')
        .select()
        .eq('calendar_id', calendarId)
        .isFilter('deleted_at', null)
        .not('rrule', 'is', null);

    final out = <Occurrence>[
      for (final r in single)
        () {
          final e = EventRow.fromJson(r);
          return Occurrence(event: e, title: e.title, start: e.start, end: e.end);
        }(),
    ];

    if (recurring.isNotEmpty) {
      final events = recurring.map(EventRow.fromJson).toList();
      final exRows = await supa
          .from('event_exceptions')
          .select()
          .inFilter('event_id', events.map((e) => e.id).toList())
          .isFilter('deleted_at', null);
      final exceptions = exRows.map(EventException.fromJson).toList();

      for (final e in events) {
        final rule = SimpleRule.parse(e.rrule);
        if (rule == null) continue;
        final length = e.end.difference(e.start);
        for (final s in rule.between(e.start, viewFrom, viewTo)) {
          final ex = exceptions.where((x) => x.eventId == e.id && x.originalStart.isAtSameMomentAs(s)).firstOrNull;
          if (ex?.isCancelled ?? false) continue;
          final start = ex?.startAt ?? s;
          out.add(Occurrence(
            event: e,
            title: ex?.title ?? e.title,
            start: start,
            end: ex?.endAt ?? start.add(length),
            originalStart: s,
          ));
        }
      }
    }

    out.sort((a, b) {
      if (a.allDay != b.allDay) return a.allDay ? -1 : 1;
      return a.start.compareTo(b.start);
    });
    return out;
  }

  Future<EventRow?> event(String id) async {
    final row = await supa.from('events').select().eq('id', id).maybeSingle();
    return row == null ? null : EventRow.fromJson(row);
  }

  Future<String> insertEvent(String calendarId, EventDraft d) async {
    final row = await supa
        .from('events')
        .insert({'calendar_id': calendarId, ...d.toColumns()})
        .select('id')
        .single();
    return row['id'] as String;
  }

  Future<MutationResult> updateEvent(String id, int baseVersion, Map<String, dynamic> changes,
      {bool force = false}) async {
    final res = await supa.rpc('update_event', params: {
      'p_event_id': id,
      'p_base_version': baseVersion,
      'p_changes': changes,
      'p_force': force,
    });
    return MutationResult.fromJson(Map<String, dynamic>.from(res as Map));
  }

  Future<MutationResult> deleteEvent(String id, int baseVersion, {bool force = false}) async {
    final res = await supa.rpc('delete_event', params: {
      'p_event_id': id,
      'p_base_version': baseVersion,
      'p_force': force,
    });
    return MutationResult.fromJson(Map<String, dynamic>.from(res as Map));
  }

  Future<MutationResult> restoreEvent(String id) async {
    final res = await supa.rpc('restore_event', params: {'p_event_id': id});
    return MutationResult.fromJson(Map<String, dynamic>.from(res as Map));
  }

  /// 重複行程只改／只刪這一次
  Future<void> upsertException({
    required String eventId,
    required DateTime originalStart,
    bool cancelled = false,
    String? title,
    DateTime? start,
    DateTime? end,
  }) =>
      supa.rpc('upsert_event_exception', params: {
        'p_event_id': eventId,
        'p_original_start': originalStart.toUtc().toIso8601String(),
        'p_is_cancelled': cancelled,
        'p_title': title,
        'p_start_at': start?.toUtc().toIso8601String(),
        'p_end_at': end?.toUtc().toIso8601String(),
      });

  /// 顯示「誰建立、誰最後修改」用
  Future<Map<String, String>> displayNames(Iterable<String> ids) async {
    final list = ids.toSet().toList();
    if (list.isEmpty) return {};
    final rows = await supa.from('profiles').select('id, display_name').inFilter('id', list);
    return {for (final r in rows) r['id'] as String: (r['display_name'] as String?) ?? ''};
  }

  // ───── 假日 ─────
  Future<List<Holiday>> holidays(DateTime from, DateTime to, {String pack = 'TW'}) async {
    final rows = await supa
        .from('holidays')
        .select('date, name, is_holiday, note')
        .eq('pack', pack)
        .gte('date', _date(from))
        .lt('date', _date(to))
        .order('date');
    return rows
        .map((r) => Holiday(
              date: DateTime.parse(r['date'] as String),
              name: r['name'] as String,
              isOff: r['is_holiday'] == true,
              note: r['note'] as String?,
            ))
        .toList();
  }
}

final repoProvider = Provider((_) => Repository());
