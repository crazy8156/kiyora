import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/supabase.dart';
import '../../l10n/app_localizations.dart';
import '../../theme/washi_theme.dart';
import 'calendar_repository.dart';

final _today = DateUtils.dateOnly(DateTime.now());
final monthProvider = StateProvider<DateTime>((_) => DateTime(_today.year, _today.month));
final selectedDayProvider = StateProvider<DateTime>((_) => _today);

final calendarsProvider = FutureProvider((ref) => ref.read(calendarRepoProvider).myCalendars());
final currentCalendarProvider = StateProvider<CalendarBook?>((_) => null);

final eventsProvider = FutureProvider<List<CalEvent>>((ref) async {
  final cal = ref.watch(currentCalendarProvider) ??
      (await ref.watch(calendarsProvider.future)).firstOrNull;
  if (cal == null) return [];
  return ref.read(calendarRepoProvider).eventsInMonth(cal.id, ref.watch(monthProvider));
});

final holidaysProvider = FutureProvider<List<Holiday>>(
  (ref) => ref.read(calendarRepoProvider).holidaysInMonth(ref.watch(monthProvider)),
);

class MonthPage extends ConsumerWidget {
  const MonthPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(monthProvider);
    final calendars = ref.watch(calendarsProvider);
    final current = ref.watch(currentCalendarProvider) ?? calendars.valueOrNull?.firstOrNull;
    final t = Theme.of(context).textTheme;
    final l = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toString();

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _CalendarSwitcher(current: current, calendars: calendars.valueOrNull ?? []),
                        Text(DateFormat.yMMMM(locale).format(month), style: t.headlineMedium),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: l.prevMonth,
                    icon: const Icon(Icons.chevron_left),
                    onPressed: () => ref.read(monthProvider.notifier).state =
                        DateTime(month.year, month.month - 1),
                  ),
                  IconButton(
                    tooltip: l.nextMonth,
                    icon: const Icon(Icons.chevron_right),
                    onPressed: () => ref.read(monthProvider.notifier).state =
                        DateTime(month.year, month.month + 1),
                  ),
                  PopupMenuButton<String>(
                    tooltip: l.more,
                    onSelected: (v) {
                      if (v == 'out') supa.auth.signOut();
                    },
                    itemBuilder: (_) => [PopupMenuItem(value: 'out', child: Text(l.signOut))],
                  ),
                ],
              ),
            ),
            const _WeekdayHeader(),
            const Divider(),
            const _MonthGrid(),
            const Expanded(child: _DayList()),
          ],
        ),
      ),
      floatingActionButton: current == null
          ? null
          : FloatingActionButton(
              tooltip: l.addEvent,
              onPressed: () => _quickAdd(context, ref, current),
              child: const Icon(Icons.add),
            ),
    );
  }

  Future<void> _quickAdd(BuildContext context, WidgetRef ref, CalendarBook cal) async {
    final day = ref.read(selectedDayProvider);
    final l = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toString();
    final title = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l.addEventOn(DateFormat.MMMd(locale).format(day))),
        content: TextField(controller: title, autofocus: true, decoration: InputDecoration(labelText: l.eventTitle)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(l.cancel)),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(88, 40)),
            onPressed: () => Navigator.pop(c, true),
            child: Text(l.save),
          ),
        ],
      ),
    );
    if (ok != true || title.text.trim().isEmpty) return;
    final start = day.add(const Duration(hours: 9));
    await ref.read(calendarRepoProvider).createEvent(
          calendarId: cal.id,
          title: title.text.trim(),
          start: start,
          end: start.add(const Duration(hours: 1)),
        );
    ref.invalidate(eventsProvider);
  }
}

class _CalendarSwitcher extends ConsumerWidget {
  const _CalendarSwitcher({required this.current, required this.calendars});
  final CalendarBook? current;
  final List<CalendarBook> calendars;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PopupMenuButton<CalendarBook>(
      tooltip: AppLocalizations.of(context).switchCalendar,
      onSelected: (c) => ref.read(currentCalendarProvider.notifier).state = c,
      itemBuilder: (_) => [for (final c in calendars) PopupMenuItem(value: c, child: Text(c.name))],
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: const BoxDecoration(color: Washi.aizome, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(current?.name ?? AppLocalizations.of(context).loading, style: const TextStyle(fontSize: 13, color: Washi.inkMuted)),
          const Icon(Icons.expand_more, size: 16, color: Washi.inkMuted),
        ],
      ),
    );
  }
}

class _WeekdayHeader extends StatelessWidget {
  const _WeekdayHeader();

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toString();
    // 2023-01-01 是週日；用 EEEEE（最短）取得在地化的星期名稱。
    final names = [for (var i = 0; i < 7; i++) DateFormat('EEEEE', locale).format(DateTime(2023, 1, 1 + i))];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        children: [
          for (var i = 0; i < 7; i++)
            Expanded(
              child: Text(
                names[i],
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11, color: i == 0 ? Washi.shu : Washi.inkMuted),
              ),
            ),
        ],
      ),
    );
  }
}

class _MonthGrid extends ConsumerWidget {
  const _MonthGrid();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(monthProvider);
    final selected = ref.watch(selectedDayProvider);
    final events = ref.watch(eventsProvider).valueOrNull ?? [];
    final holidays = ref.watch(holidaysProvider).valueOrNull ?? [];

    // 週日開頭；前後補上個月與下個月的日期，湊滿整週。
    final first = DateTime(month.year, month.month, 1);
    final start = first.subtract(Duration(days: first.weekday % 7));
    final daysInMonth = DateUtils.getDaysInMonth(month.year, month.month);
    final weeks = ((first.weekday % 7) + daysInMonth + 6) ~/ 7;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        children: [
          for (var w = 0; w < weeks; w++)
            Row(
              children: [
                for (var d = 0; d < 7; d++)
                  Expanded(
                    child: _DayCell(
                      day: DateTime(start.year, start.month, start.day + w * 7 + d),
                      inMonth: DateTime(start.year, start.month, start.day + w * 7 + d).month == month.month,
                      selected: DateUtils.isSameDay(selected, DateTime(start.year, start.month, start.day + w * 7 + d)),
                      events: events,
                      holidays: holidays,
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _DayCell extends ConsumerWidget {
  const _DayCell({
    required this.day,
    required this.inMonth,
    required this.selected,
    required this.events,
    required this.holidays,
  });
  final DateTime day;
  final bool inMonth;
  final bool selected;
  final List<CalEvent> events;
  final List<Holiday> holidays;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isToday = DateUtils.isSameDay(day, _today);
    final holiday = holidays.where((h) => DateUtils.isSameDay(h.date, day)).firstOrNull;
    final dayEvents = events.where((e) => DateUtils.isSameDay(e.day, day)).toList();
    final red = inMonth && (day.weekday == DateTime.sunday || (holiday?.isOff ?? false));

    final chips = <Widget>[
      if (holiday != null) _Chip(holiday.name, Washi.shu, Washi.shuTint),
      for (final e in dayEvents) _Chip(e.title, Washi.members[0].$1, Washi.members[0].$2),
    ];

    return InkWell(
      onTap: inMonth ? () => ref.read(selectedDayProvider.notifier).state = day : null,
      child: Container(
        height: 76,
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        decoration: BoxDecoration(
          color: selected && !isToday ? Washi.paperDeep : null,
          border: const Border(bottom: BorderSide(color: Washi.rule)),
        ),
        child: Column(
          children: [
            Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: isToday ? const BoxDecoration(color: Washi.aizome, shape: BoxShape.circle) : null,
              child: Text(
                '${day.day}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: isToday ? FontWeight.w700 : FontWeight.w400,
                  color: isToday
                      ? Colors.white
                      : !inMonth
                          ? Washi.border
                          : red
                              ? Washi.shu
                              : Washi.ink,
                ),
              ),
            ),
            const SizedBox(height: 3),
            ...chips.take(2),
            if (chips.length > 2)
              Text('+${chips.length - 2}', style: const TextStyle(fontSize: 9, color: Washi.inkMuted)),
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.text, this.fg, this.bg);
  final String text;
  final Color fg;
  final Color bg;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 3),
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(4)),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 9, fontWeight: FontWeight.w500, color: fg),
      ),
    );
  }
}

class _DayList extends ConsumerWidget {
  const _DayList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final day = ref.watch(selectedDayProvider);
    final events = ref.watch(eventsProvider);
    final t = Theme.of(context).textTheme;
    final l = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toString();
    final time = DateFormat.Hm(locale);

    return events.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text(l.loadFailed('$e'), style: const TextStyle(color: Washi.shu))),
      data: (all) {
        final list = all.where((e) => DateUtils.isSameDay(e.day, day)).toList()
          ..sort((a, b) => (a.start ?? a.day).compareTo(b.start ?? b.day));
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 96),
          children: [
            Row(
              children: [
                Expanded(child: Text(DateFormat.MMMEd(locale).format(day), style: t.titleMedium)),
                Text(l.eventCount(list.length), style: const TextStyle(fontSize: 12, color: Washi.inkMuted)),
              ],
            ),
            const SizedBox(height: 8),
            if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(l.noEvents, style: const TextStyle(color: Washi.inkMuted)),
              ),
            for (final e in list)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Washi.rule))),
                child: Row(
                  children: [
                    SizedBox(
                      width: 48,
                      child: Text(
                        e.allDay ? l.allDay : '${time.format(e.start!)}\n${e.end == null ? '' : time.format(e.end!)}',
                        style: const TextStyle(fontSize: 12, height: 1.35, color: Washi.inkMuted, fontFamily: 'monospace'),
                      ),
                    ),
                    Container(width: 3, height: 34, color: Washi.members[0].$1),
                    const SizedBox(width: 12),
                    Expanded(child: Text(e.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500))),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}
