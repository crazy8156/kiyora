import 'package:flutter/material.dart';

enum Role { owner, editor, viewer }

Role roleFrom(String? s) => Role.values.firstWhere((r) => r.name == s, orElse: () => Role.viewer);

class CalendarBook {
  CalendarBook({
    required this.id,
    required this.name,
    required this.isPrivate,
    required this.myRole,
    this.color,
  });

  final String id;
  final String name;
  final String? color;
  final bool isPrivate;
  final Role myRole;

  bool get canEdit => myRole != Role.viewer;
  bool get isOwner => myRole == Role.owner;
}

class Member {
  Member({
    required this.userId,
    required this.role,
    required this.displayName,
    required this.joinedAt,
    required this.isMe,
  });

  final String userId;
  final Role role;
  final String displayName;
  final DateTime joinedAt;
  final bool isMe;

  String get initial => displayName.isEmpty ? '?' : displayName.characters.first.toUpperCase();

  factory Member.fromJson(Map<String, dynamic> j) => Member(
        userId: j['user_id'] as String,
        role: roleFrom(j['role'] as String?),
        displayName: (j['display_name'] as String?) ?? '',
        joinedAt: DateTime.parse(j['joined_at'] as String).toLocal(),
        isMe: j['is_me'] == true,
      );
}

/// 資料庫裡的一筆行程（重複行程只有一筆規則）。
class EventRow {
  EventRow({
    required this.id,
    required this.calendarId,
    required this.title,
    required this.version,
    required this.updatedAt,
    this.location,
    this.notes,
    this.startAt,
    this.endAt,
    this.startDate,
    this.endDate,
    this.rrule,
    this.createdBy,
    this.updatedBy,
    this.createdAt,
    this.deletedAt,
  });

  final String id;
  final String calendarId;
  final String title;
  final String? location;
  final String? notes;
  final DateTime? startAt; // 本地時間
  final DateTime? endAt;
  final DateTime? startDate; // 全天行程，日期（含當天）
  final DateTime? endDate;
  final String? rrule;
  final int version;
  final String? createdBy;
  final String? updatedBy;
  final DateTime? createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  bool get allDay => startAt == null;
  bool get recurring => rrule != null && rrule!.isNotEmpty;
  DateTime get start => startAt ?? startDate!;
  DateTime get end => endAt ?? endDate!;

  static DateTime? _ts(dynamic v) => v == null ? null : DateTime.parse(v as String).toLocal();
  static DateTime? _date(dynamic v) => v == null ? null : DateTime.parse(v as String);

  factory EventRow.fromJson(Map<String, dynamic> j) => EventRow(
        id: j['id'] as String,
        calendarId: j['calendar_id'] as String,
        title: j['title'] as String,
        location: j['location'] as String?,
        notes: j['notes'] as String?,
        startAt: _ts(j['start_at']),
        endAt: _ts(j['end_at']),
        startDate: _date(j['start_date']),
        endDate: _date(j['end_date']),
        rrule: j['rrule'] as String?,
        version: (j['version'] as num).toInt(),
        createdBy: j['created_by'] as String?,
        updatedBy: j['updated_by'] as String?,
        createdAt: _ts(j['created_at']),
        updatedAt: _ts(j['updated_at']) ?? DateTime.now(),
        deletedAt: _ts(j['deleted_at']),
      );
}

/// 重複行程的單次例外。
class EventException {
  EventException({
    required this.eventId,
    required this.originalStart,
    required this.isCancelled,
    this.title,
    this.startAt,
    this.endAt,
  });

  final String eventId;
  final DateTime originalStart;
  final bool isCancelled;
  final String? title;
  final DateTime? startAt;
  final DateTime? endAt;

  factory EventException.fromJson(Map<String, dynamic> j) => EventException(
        eventId: j['event_id'] as String,
        originalStart: DateTime.parse(j['original_start'] as String).toLocal(),
        isCancelled: j['is_cancelled'] == true,
        title: j['title'] as String?,
        startAt: j['start_at'] == null ? null : DateTime.parse(j['start_at'] as String).toLocal(),
        endAt: j['end_at'] == null ? null : DateTime.parse(j['end_at'] as String).toLocal(),
      );
}

/// 畫面上的一次行程：一般行程就是它本身；重複行程是展開後的某一次。
class Occurrence {
  Occurrence({
    required this.event,
    required this.title,
    required this.start,
    required this.end,
    this.originalStart,
  });

  final EventRow event;
  final String title;
  final DateTime start;
  final DateTime end;

  /// 重複行程的「原本是哪一次」，寫例外時用；一般行程為 null。
  final DateTime? originalStart;

  bool get allDay => event.allDay;
  bool get isRecurring => originalStart != null;

  /// 全天行程顯示在每一天；一般行程只顯示在開始那天。
  bool coversDay(DateTime day) {
    final d = DateUtils.dateOnly(day);
    if (!allDay) return DateUtils.isSameDay(start, d);
    return !d.isBefore(DateUtils.dateOnly(start)) && !d.isAfter(DateUtils.dateOnly(end));
  }
}

class Holiday {
  Holiday({required this.date, required this.name, required this.isOff, this.note});
  final DateTime date;
  final String name;
  final bool isOff;
  final String? note;
}

class Invitation {
  Invitation({
    required this.id,
    required this.token,
    required this.role,
    required this.maxUses,
    required this.useCount,
    required this.expiresAt,
  });

  final String id;
  final String token;
  final Role role;
  final int maxUses;
  final int useCount;
  final DateTime expiresAt;

  int get remaining => maxUses - useCount;

  /// 之後設定好 Universal Links / App Links 再換成 https 網址。
  String get link => 'kiyora://join?token=$token';

  factory Invitation.fromJson(Map<String, dynamic> j) => Invitation(
        id: j['id'] as String,
        token: j['token'] as String,
        role: roleFrom(j['role'] as String?),
        maxUses: (j['max_uses'] as num).toInt(),
        useCount: (j['use_count'] as num).toInt(),
        expiresAt: DateTime.parse(j['expires_at'] as String).toLocal(),
      );
}

/// update_event / delete_event 的回傳。
class MutationResult {
  MutationResult({
    required this.status,
    this.server,
    this.conflictFields = const [],
    this.lastChangedBy,
    this.lastChangedAt,
  });

  final String status; // ok | merged | conflict | deleted
  final EventRow? server;
  final List<String> conflictFields;
  final String? lastChangedBy;
  final DateTime? lastChangedAt;

  bool get isOk => status == 'ok' || status == 'merged';

  factory MutationResult.fromJson(Map<String, dynamic> j) => MutationResult(
        status: j['status'] as String,
        server: j['server'] == null ? null : EventRow.fromJson(Map<String, dynamic>.from(j['server'] as Map)),
        conflictFields: ((j['conflict_fields'] as List?) ?? const []).cast<String>(),
        lastChangedBy: j['last_changed_by'] as String?,
        lastChangedAt: j['last_changed_at'] == null ? null : DateTime.parse(j['last_changed_at'] as String).toLocal(),
      );
}
