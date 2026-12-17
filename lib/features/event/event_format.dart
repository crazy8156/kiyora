import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../data/models.dart';
import '../../data/recurrence.dart';
import '../../l10n/app_localizations.dart';

String repeatLabel(Repeat r, AppLocalizations l) => switch (r) {
      Repeat.none => l.repeatNone,
      Repeat.daily => l.repeatDaily,
      Repeat.weekly => l.repeatWeekly,
      Repeat.monthly => l.repeatMonthly,
      Repeat.yearly => l.repeatYearly,
    };

/// 「12月13日 週日\n18:00 – 20:00」；跨日或全天另外處理。
String formatOccurrenceTime(Occurrence o, String locale, AppLocalizations l) {
  final day = DateFormat.MMMEd(locale);
  final hm = DateFormat.Hm(locale);
  final sameDay = DateUtils.isSameDay(o.start, o.end);
  if (o.allDay) {
    return sameDay ? '${day.format(o.start)}\n${l.allDay}' : '${day.format(o.start)} – ${day.format(o.end)}\n${l.allDay}';
  }
  if (sameDay) return '${day.format(o.start)}\n${hm.format(o.start)} – ${hm.format(o.end)}';
  return '${day.format(o.start)} ${hm.format(o.start)}\n– ${day.format(o.end)} ${hm.format(o.end)}';
}

/// 衝突畫面用：把資料庫欄位值轉成人看得懂的字
String fieldLabel(String field, AppLocalizations l) => switch (field) {
      'title' => l.eventTitle,
      'location' => l.location,
      'notes' => l.notes,
      'start_at' || 'start_date' => l.start,
      'end_at' || 'end_date' => l.end,
      'rrule' => l.repeat,
      _ => field,
    };

String fieldValue(String field, dynamic value, String locale, AppLocalizations l) {
  if (value == null || (value is String && value.isEmpty)) return '—';
  switch (field) {
    case 'start_at':
    case 'end_at':
      return DateFormat.MMMEd(locale).add_Hm().format(DateTime.parse(value as String).toLocal());
    case 'start_date':
    case 'end_date':
      return DateFormat.MMMEd(locale).format(DateTime.parse(value as String));
    case 'rrule':
      return repeatLabel(repeatFromRule(value as String), l);
    default:
      return value.toString();
  }
}
