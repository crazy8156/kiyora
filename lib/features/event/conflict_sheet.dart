import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../data/repository.dart';
import '../../l10n/app_localizations.dart';
import '../../theme/washi_theme.dart';
import 'event_format.dart';

enum ConflictChoice { mine, theirs }

/// 修改衝突：只並排顯示衝突的欄位，其他欄位會自動合併。對應設計畫布「修改衝突」。
Future<ConflictChoice?> showConflictSheet(
  BuildContext context, {
  required MutationResult result,
  required Map<String, dynamic> myChanges,
  required String otherName,
  required String minutesAgo,
}) {
  final l = AppLocalizations.of(context);
  final locale = Localizations.localeOf(context).toString();
  final theirs = EventDraft.columnsOf(result.server!);

  // start_at 與 start_date 視為同一個「開始」欄位，只顯示一次
  final fields = <String>[];
  for (final f in result.conflictFields) {
    if (fields.any((x) => fieldLabel(x, l) == fieldLabel(f, l))) continue;
    fields.add(f);
  }

  return showModalBottomSheet<ConflictChoice>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(color: Washi.border, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 18),
            Text(l.conflictTitle, style: Theme.of(c).textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              l.conflictMessage(otherName, minutesAgo, fields.length),
              style: const TextStyle(fontSize: 13, height: 1.55, color: Washi.inkMuted),
            ),
            const SizedBox(height: 18),
            Container(
              decoration: BoxDecoration(
                border: Border.all(color: Washi.rule),
                borderRadius: BorderRadius.circular(12),
              ),
              clipBehavior: Clip.antiAlias,
              child: Table(
                columnWidths: const {0: FixedColumnWidth(64), 1: FlexColumnWidth(), 2: FlexColumnWidth()},
                border: const TableBorder(horizontalInside: BorderSide(color: Washi.rule)),
                children: [
                  TableRow(
                    decoration: const BoxDecoration(color: Color(0xFFFAF7F2)),
                    children: [
                      const _Cell(''),
                      _Cell(l.conflictMine, muted: true),
                      _Cell(l.conflictTheirs(otherName), muted: true),
                    ],
                  ),
                  for (final f in fields)
                    TableRow(children: [
                      _Cell(fieldLabel(f, l), muted: true, small: true),
                      _Cell(fieldValue(f, myChanges[f], locale, l)),
                      _Cell(fieldValue(f, theirs[f], locale, l)),
                    ]),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(l.conflictAutoMerged, style: const TextStyle(fontSize: 12, color: Washi.inkMuted)),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      foregroundColor: Washi.ink,
                      side: const BorderSide(color: Washi.border),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () => Navigator.pop(c, ConflictChoice.theirs),
                    child: Text(l.useTheirs(otherName)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.pop(c, ConflictChoice.mine),
                    child: Text(l.useMine),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _Cell extends StatelessWidget {
  const _Cell(this.text, {this.muted = false, this.small = false});

  final String text;
  final bool muted;
  final bool small;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        child: Text(
          text,
          style: TextStyle(
            fontSize: small || muted ? 12 : 14,
            height: 1.4,
            color: muted ? Washi.inkMuted : Washi.ink,
          ),
        ),
      );
}
