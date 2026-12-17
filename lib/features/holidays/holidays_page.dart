import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repository.dart';
import '../../l10n/app_localizations.dart';
import '../../theme/washi_theme.dart';
import '../../widgets/common.dart';

final _yearProvider = StateProvider.autoDispose<int>((_) => today.month == 12 ? today.year + 1 : today.year);

final _yearHolidaysProvider = FutureProvider.autoDispose.family<List<Holiday>, int>(
  (ref, year) => ref.watch(repoProvider).holidays(DateTime(year), DateTime(year + 1)),
);

/// 對應設計畫布「台灣節日」：依季分組，其他節日包上鎖（之後付費）
class HolidaysPage extends ConsumerWidget {
  const HolidaysPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context).toString();
    final year = ref.watch(_yearProvider);
    final async = ref.watch(_yearHolidaysProvider(year));

    return Scaffold(
      appBar: PageHeader(actions: [
        IconButton(
          tooltip: l.prevYear,
          icon: const Icon(Icons.chevron_left),
          onPressed: () => ref.read(_yearProvider.notifier).state--,
        ),
        Center(child: Text('$year', style: const TextStyle(fontFamily: 'monospace', color: Washi.inkMuted))),
        IconButton(
          tooltip: l.nextYear,
          icon: const Icon(Icons.chevron_right),
          onPressed: () => ref.read(_yearProvider.notifier).state++,
        ),
      ]),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 40),
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Washi.rule))),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l.holidays, style: t.headlineMedium),
                const SizedBox(height: 8),
                Text(l.holidaysSubtitle, style: const TextStyle(fontSize: 13, height: 1.5, color: Washi.inkMuted)),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _PackChip(label: l.packTaiwan, selected: true),
                    _PackChip(label: l.packJapan, locked: true, onTap: () => showToast(context, l.packComingSoon)),
                    _PackChip(label: l.packSolarTerms, locked: true, onTap: () => showToast(context, l.packComingSoon)),
                  ],
                ),
              ],
            ),
          ),
          ...async.when(
            loading: () => [const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))],
            error: (e, _) => [Padding(padding: const EdgeInsets.all(24), child: Text(l.loadFailed('$e')))],
            data: (list) {
              if (list.isEmpty) {
                return [
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(l.holidaysEmpty(year), style: const TextStyle(color: Washi.inkMuted)),
                  ),
                ];
              }
              final quarters = [l.q1, l.q2, l.q3, l.q4];
              return [
                for (var q = 0; q < 4; q++)
                  if (list.any((h) => (h.date.month - 1) ~/ 3 == q))
                    _Quarter(
                      title: quarters[q],
                      items: list.where((h) => (h.date.month - 1) ~/ 3 == q).toList(),
                      locale: locale,
                    ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                  child: Text(l.holidaysSource, style: const TextStyle(fontSize: 11, height: 1.5, color: Washi.inkMuted)),
                ),
              ];
            },
          ),
        ],
      ),
    );
  }
}

class _Quarter extends StatelessWidget {
  const _Quarter({required this.title, required this.items, required this.locale});

  final String title;
  final List<Holiday> items;
  final String locale;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final md = DateFormat('MM/dd');
    final dow = DateFormat.E(locale);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.only(bottom: 8),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Washi.rule))),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
                Text(l.holidayCount(items.length), style: const TextStyle(fontSize: 11, color: Washi.inkMuted)),
              ],
            ),
          ),
          for (final h in items)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Washi.rule))),
              child: Row(
                children: [
                  SizedBox(
                    width: 48,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(md.format(h.date), style: const TextStyle(fontFamily: 'monospace', fontSize: 12, color: Washi.inkMuted)),
                        Text(dow.format(h.date), style: const TextStyle(fontSize: 11, color: Washi.inkMuted)),
                      ],
                    ),
                  ),
                  Container(
                    width: 3,
                    height: 36,
                    margin: const EdgeInsets.only(right: 12),
                    decoration: BoxDecoration(
                      color: h.isOff ? Washi.shu : Washi.members[2].$1,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(h.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                        if (h.note != null)
                          Text(h.note!, style: const TextStyle(fontSize: 12, height: 1.4, color: Washi.inkMuted)),
                      ],
                    ),
                  ),
                  if (h.isOff)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(color: Washi.shuTint, borderRadius: BorderRadius.circular(10)),
                      child: Text(l.dayOff, style: const TextStyle(fontSize: 11, color: Washi.shu, fontWeight: FontWeight.w500)),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _PackChip extends StatelessWidget {
  const _PackChip({required this.label, this.selected = false, this.locked = false, this.onTap});

  final String label;
  final bool selected;
  final bool locked;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: selected ? Washi.aizome : Colors.transparent,
        shape: StadiumBorder(side: BorderSide(color: selected ? Washi.aizome : Washi.border)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (locked) ...[
                  const Icon(Icons.lock_outline, size: 14, color: Washi.inkMuted),
                  const SizedBox(width: 6),
                ],
                Text(
                  label,
                  style: TextStyle(fontSize: 13, color: selected ? Colors.white : Washi.inkMuted, fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
        ),
      );
}
