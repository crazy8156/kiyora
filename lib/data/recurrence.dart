import 'package:flutter/material.dart';

/// V1 支援的重複方式。資料庫存 RFC 5545 子集合：FREQ、INTERVAL、UNTIL、COUNT。
enum Repeat { none, daily, weekly, monthly, yearly }

extension RepeatRule on Repeat {
  String? get rrule => switch (this) {
        Repeat.none => null,
        Repeat.daily => 'FREQ=DAILY',
        Repeat.weekly => 'FREQ=WEEKLY',
        Repeat.monthly => 'FREQ=MONTHLY',
        Repeat.yearly => 'FREQ=YEARLY',
      };
}

Repeat repeatFromRule(String? rrule) {
  final r = SimpleRule.parse(rrule);
  if (r == null) return Repeat.none;
  return switch (r.freq) {
    'DAILY' => Repeat.daily,
    'WEEKLY' => Repeat.weekly,
    'MONTHLY' => Repeat.monthly,
    'YEARLY' => Repeat.yearly,
    _ => Repeat.none,
  };
}

class SimpleRule {
  SimpleRule({required this.freq, this.interval = 1, this.until, this.count});

  final String freq;
  final int interval;
  final DateTime? until;
  final int? count;

  static SimpleRule? parse(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final body = raw.trim().replaceFirst(RegExp(r'^RRULE:', caseSensitive: false), '');
    final parts = <String, String>{};
    for (final p in body.split(';')) {
      final i = p.indexOf('=');
      if (i > 0) parts[p.substring(0, i).toUpperCase()] = p.substring(i + 1);
    }
    final freq = parts['FREQ']?.toUpperCase();
    if (freq == null || !const ['DAILY', 'WEEKLY', 'MONTHLY', 'YEARLY'].contains(freq)) return null;
    return SimpleRule(
      freq: freq,
      interval: int.tryParse(parts['INTERVAL'] ?? '') ?? 1,
      until: _parseUntil(parts['UNTIL']),
      count: int.tryParse(parts['COUNT'] ?? ''),
    );
  }

  /// UNTIL 可能是 20270131 或 20270131T000000Z
  static DateTime? _parseUntil(String? v) {
    if (v == null || v.length < 8) return null;
    final y = int.tryParse(v.substring(0, 4));
    final m = int.tryParse(v.substring(4, 6));
    final d = int.tryParse(v.substring(6, 8));
    if (y == null || m == null || d == null) return null;
    return DateTime(y, m, d, 23, 59, 59);
  }

  /// 第 k 次（從 0 起算）的開始時間；月或年遇到不存在的日期（31 號、2/29）回傳 null，依 RFC 5545 跳過。
  DateTime? _nth(DateTime s, int k) {
    final step = k * interval;
    switch (freq) {
      case 'DAILY':
        return DateTime(s.year, s.month, s.day + step, s.hour, s.minute);
      case 'WEEKLY':
        return DateTime(s.year, s.month, s.day + 7 * step, s.hour, s.minute);
      case 'MONTHLY':
        final m = DateTime(s.year, s.month + step, 1);
        if (s.day > DateUtils.getDaysInMonth(m.year, m.month)) return null;
        return DateTime(m.year, m.month, s.day, s.hour, s.minute);
      case 'YEARLY':
        if (s.day > DateUtils.getDaysInMonth(s.year + step, s.month)) return null;
        return DateTime(s.year + step, s.month, s.day, s.hour, s.minute);
    }
    return null;
  }

  /// [from, to) 之間每一次的開始時間（本地時間）。
  List<DateTime> between(DateTime start, DateTime from, DateTime to) {
    final out = <DateTime>[];
    // 每天、每週可以直接跳到區間附近，不用從頭數
    var k = 0;
    if (freq == 'DAILY' || freq == 'WEEKLY') {
      final days = (freq == 'DAILY' ? 1 : 7) * interval;
      final gap = from.difference(start).inDays ~/ days - 1;
      if (gap > 0) k = gap;
    }
    var produced = k; // 每天、每週沒有跳過的日期，第 k 次就是第 k 個
    for (var guard = 0; guard < 2000; guard++, k++) {
      final d = _nth(start, k);
      if (d == null) continue;
      produced++;
      if (count != null && produced > count!) break;
      if (until != null && d.isAfter(until!)) break;
      if (!d.isBefore(to)) break;
      if (!d.isBefore(from)) out.add(d);
    }
    return out;
  }
}
