import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/supabase.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repository.dart';
import '../../l10n/app_localizations.dart';
import '../../theme/washi_theme.dart';
import '../../widgets/common.dart';
import '../event/event_edit_page.dart';

class MonthPage extends ConsumerWidget {
  const MonthPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(monthProvider);
    final cal = ref.watch(currentCalendarProvider);
    final t = Theme.of(context).textTheme;
    final l = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toString();

    // 前景時即時同步目前這本
    if (cal != null) ref.watch(realtimeProvider(cal.id));

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          color: Washi.aizome,
          onRefresh: () async {
            refreshCalendarData(ref);
            await ref.read(occurrencesProvider.future);
          },
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 4, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const _CalendarSwitcher(),
                            Text(DateFormat.yMMMM(locale).format(month), style: t.headlineMedium),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          ref.read(monthProvider.notifier).state = DateTime(today.year, today.month);
                          ref.read(selectedDayProvider.notifier).state = today;
                        },
                        child: Text(l.today),
                      ),
                      IconButton(
                        tooltip: l.prevMonth,
                        icon: const Icon(Icons.chevron_left),
                        onPressed: () => ref.read(monthProvider.notifier).state = DateTime(month.year, month.month - 1),
                      ),
                      IconButton(
                        tooltip: l.nextMonth,
                        icon: const Icon(Icons.chevron_right),
                        onPressed: () => ref.read(monthProvider.notifier).state = DateTime(month.year, month.month + 1),
                      ),
                      const _MoreMenu(),
                    ],
                  ),
                ),
              ),
              const SliverToBoxAdapter(child: _WeekdayHeader()),
              const SliverToBoxAdapter(child: Divider()),
              SliverToBoxAdapter(
                child: GestureDetector(
                  // 左右滑動換月
                  onHorizontalDragEnd: (d) {
                    final v = d.primaryVelocity ?? 0;
                    if (v.abs() < 200) return;
                    ref.read(monthProvider.notifier).state = DateTime(month.year, month.month + (v < 0 ? 1 : -1));
                  },
                  child: const _MonthGrid(),
                ),
              ),
              const _DayList(),
            ],
          ),
        ),
      ),
      floatingActionButton: cal == null || !cal.canEdit
          ? null
          : FloatingActionButton(
              tooltip: l.addEvent,
              onPressed: () => context.push('/edit', extra: EditArgs(initialDay: ref.read(selectedDayProvider))),
              child: const Icon(Icons.add),
            ),
    );
  }
}

class _CalendarSwitcher extends ConsumerWidget {
  const _CalendarSwitcher();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final cal = ref.watch(currentCalendarProvider);
    final calendars = ref.watch(calendarsProvider).valueOrNull ?? const <CalendarBook>[];

    return PopupMenuButton<String>(
      tooltip: l.switchCalendar,
      position: PopupMenuPosition.under,
      onSelected: (v) async {
        if (v == '+') {
          final name = await promptText(context, title: l.newCalendar, hint: l.newCalendarHint, ok: l.create, cancel: l.cancel);
          if (name == null || name.trim().isEmpty) return;
          final id = await ref.read(repoProvider).createCalendar(name.trim());
          if (id == null) {
            if (context.mounted) showToast(context, l.calendarLimitReached);
            return;
          }
          ref.read(currentCalendarIdProvider.notifier).state = id;
          ref.invalidate(calendarsProvider);
        } else {
          ref.read(currentCalendarIdProvider.notifier).state = v;
        }
      },
      itemBuilder: (_) => [
        for (final c in calendars)
          CheckedPopupMenuItem(
            value: c.id,
            checked: c.id == cal?.id,
            child: Text(c.name),
          ),
        const PopupMenuDivider(),
        PopupMenuItem(value: '+', child: Row(children: [const Icon(Icons.add, size: 18), const SizedBox(width: 8), Text(l.newCalendar)])),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CalendarTag(cal?.name ?? l.loading),
            const Icon(Icons.expand_more, size: 16, color: Washi.inkMuted),
          ],
        ),
      ),
    );
  }
}

class _MoreMenu extends ConsumerWidget {
  const _MoreMenu();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    return PopupMenuButton<String>(
      tooltip: l.more,
      icon: const Icon(Icons.more_horiz),
      position: PopupMenuPosition.under,
      onSelected: (v) {
        switch (v) {
          case 'members':
            context.push('/members');
          case 'join':
            context.push('/join');
          case 'holidays':
            context.push('/holidays');
          case 'out':
            supa.auth.signOut();
        }
      },
      itemBuilder: (_) => [
        _item('members', Icons.group_outlined, l.membersMenu),
        _item('join', Icons.login, l.joinMenu),
        _item('holidays', Icons.event_outlined, l.holidays),
        const PopupMenuDivider(),
        _item('out', Icons.logout, l.signOut),
      ],
    );
  }

  PopupMenuItem<String> _item(String v, IconData icon, String label) => PopupMenuItem(
        value: v,
        child: Row(children: [Icon(icon, size: 18, color: Washi.inkMuted), const SizedBox(width: 10), Text(label)]),
      );
}

class _WeekdayHeader extends StatelessWidget {
  const _WeekdayHeader();

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toString();
    // 2023-01-01 是週日；用 EEEEE（最短）取得在地化的星期名稱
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
    final occurrences = ref.watch(occurrencesProvider).valueOrNull ?? const <Occurrence>[];
    final holidays = ref.watch(holidaysProvider).valueOrNull ?? const <Holiday>[];
    final cal = ref.watch(currentCalendarProvider);
    final colors = cal == null ? const <String, (Color, Color)>{} : ref.watch(memberColorsProvider(cal.id));

    // 週日開頭；前後補上個月與下個月的日期，湊滿整週
    final first = DateTime(month.year, month.month, 1);
    final start = DateTime(first.year, first.month, first.day - first.weekday % 7);
    final weeks = ((first.weekday % 7) + DateUtils.getDaysInMonth(month.year, month.month) + 6) ~/ 7;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        children: [
          for (var w = 0; w < weeks; w++)
            Row(
              children: [
                for (var d = 0; d < 7; d++)
                  Expanded(
                    child: Builder(builder: (_) {
                      final day = DateTime(start.year, start.month, start.day + w * 7 + d);
                      return _DayCell(
                        day: day,
                        inMonth: day.month == month.month,
                        selected: DateUtils.isSameDay(selected, day),
                        occurrences: occurrences.where((o) => o.coversDay(day)).toList(),
                        holiday: holidays.where((h) => DateUtils.isSameDay(h.date, day)).firstOrNull,
                        colors: colors,
                      );
                    }),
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
    required this.occurrences,
    required this.holiday,
    required this.colors,
  });

  final DateTime day;
  final bool inMonth;
  final bool selected;
  final List<Occurrence> occurrences;
  final Holiday? holiday;
  final Map<String, (Color, Color)> colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isToday = DateUtils.isSameDay(day, today);
    final red = day.weekday == DateTime.sunday || (holiday?.isOff ?? false);

    final chips = <Widget>[
      if (holiday != null) _Chip(holiday!.name, Washi.shu, Washi.shuTint),
      for (final o in occurrences)
        () {
          final (fg, bg) = colorFor(colors, o.event.createdBy);
          return _Chip(o.title, fg, bg);
        }(),
    ];

    return InkWell(
      onTap: () {
        ref.read(selectedDayProvider.notifier).state = day;
        if (!inMonth) ref.read(monthProvider.notifier).state = DateTime(day.year, day.month);
      },
      child: Container(
        height: 76,
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        decoration: BoxDecoration(
          color: selected && !isToday ? Washi.paperDeep : null,
          border: const Border(bottom: BorderSide(color: Washi.rule)),
        ),
        child: Opacity(
          opacity: inMonth ? 1 : 0.35,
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
                    color: isToday ? Colors.white : (red ? Washi.shu : Washi.ink),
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
  Widget build(BuildContext context) => Container(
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

class _DayList extends ConsumerWidget {
  const _DayList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final day = ref.watch(selectedDayProvider);
    final async = ref.watch(occurrencesProvider);
    final holidays = ref.watch(holidaysProvider).valueOrNull ?? const <Holiday>[];
    final cal = ref.watch(currentCalendarProvider);
    final colors = cal == null ? const <String, (Color, Color)>{} : ref.watch(memberColorsProvider(cal.id));
    final t = Theme.of(context).textTheme;
    final l = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toString();
    final hm = DateFormat.Hm(locale);

    return async.when(
      loading: () => const SliverToBoxAdapter(
        child: Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())),
      ),
      error: (e, _) => SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(l.loadFailed('$e'), style: const TextStyle(color: Washi.shu)),
        ),
      ),
      data: (all) {
        final list = all.where((o) => o.coversDay(day)).toList();
        final holiday = holidays.where((h) => DateUtils.isSameDay(h.date, day)).firstOrNull;
        return SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 96),
          sliver: SliverList.list(children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(child: Text(DateFormat.MMMEd(locale).format(day), style: t.titleMedium)),
                Text(l.eventCount(list.length), style: const TextStyle(fontSize: 12, color: Washi.inkMuted)),
              ],
            ),
            if (holiday != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(holiday.name, style: const TextStyle(fontSize: 12, color: Washi.shu)),
              ),
            const SizedBox(height: 8),
            if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(l.noEvents, style: const TextStyle(color: Washi.inkMuted)),
              ),
            for (final o in list)
              InkWell(
                onTap: () => context.push('/event', extra: o),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Washi.rule))),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 48,
                        child: Text(
                          o.allDay ? l.allDay : '${hm.format(o.start)}\n${hm.format(o.end)}',
                          style: const TextStyle(fontSize: 12, height: 1.35, color: Washi.inkMuted, fontFamily: 'monospace'),
                        ),
                      ),
                      Container(
                        width: 3,
                        height: 34,
                        decoration: BoxDecoration(
                          color: colorFor(colors, o.event.createdBy).$1,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(o.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                            if (o.event.location != null || o.isRecurring)
                              Text(
                                [
                                  if (o.isRecurring) '↻',
                                  if (o.event.location != null) o.event.location!,
                                ].join('  '),
                                style: const TextStyle(fontSize: 12, color: Washi.inkMuted),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ]),
        );
      },
    );
  }
}
