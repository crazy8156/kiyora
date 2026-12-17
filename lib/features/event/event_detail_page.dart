import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/recurrence.dart';
import '../../data/repository.dart';
import '../../l10n/app_localizations.dart';
import '../../theme/washi_theme.dart';
import '../../widgets/common.dart';
import 'event_edit_page.dart';
import 'event_format.dart';

final _eventProvider = FutureProvider.autoDispose.family<EventRow?, String>(
  (ref, id) => ref.watch(repoProvider).event(id),
);

final _namesProvider = FutureProvider.autoDispose.family<Map<String, String>, String>((ref, ids) {
  return ref.watch(repoProvider).displayNames(ids.split(',').where((s) => s.isNotEmpty));
});

class EventDetailPage extends ConsumerWidget {
  const EventDetailPage({super.key, required this.occurrence});

  final Occurrence occurrence;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final cal = ref.watch(currentCalendarProvider);
    final async = ref.watch(_eventProvider(occurrence.event.id));
    final event = async.valueOrNull ?? occurrence.event;
    final canEdit = cal?.canEdit ?? false;

    return Scaffold(
      appBar: PageHeader(actions: [
        if (canEdit && event.deletedAt == null) ...[
          IconButton(
            tooltip: l.edit,
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => _edit(context, ref, event),
          ),
          IconButton(
            tooltip: l.delete,
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _delete(context, ref, event),
          ),
        ],
      ]),
      body: event.deletedAt != null
          ? Center(child: Text(l.eventGone, style: const TextStyle(color: Washi.inkMuted)))
          : _Body(occurrence: occurrence, event: event),
    );
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, EventRow event) async {
    final l = AppLocalizations.of(context);
    var scope = EditScope.all;
    if (occurrence.isRecurring) {
      final picked = await pickFromSheet<EditScope>(
        context,
        title: l.editScopeTitle,
        options: [(EditScope.thisOne, l.scopeThisOnly), (EditScope.all, l.scopeAll)],
      );
      if (picked == null) return;
      scope = picked;
    }
    if (!context.mounted) return;
    final saved = await context.push<bool>('/edit', extra: EditArgs(event: event, occurrence: occurrence, scope: scope));
    if (saved == true) {
      ref.invalidate(_eventProvider(event.id));
      ref.invalidate(occurrencesProvider);
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, EventRow event) async {
    final l = AppLocalizations.of(context);
    final repo = ref.read(repoProvider);

    if (occurrence.isRecurring) {
      final scope = await pickFromSheet<EditScope>(
        context,
        title: l.deleteScopeTitle,
        options: [(EditScope.thisOne, l.deleteOnlyThis), (EditScope.all, l.deleteAll)],
      );
      if (scope == null) return;
      if (scope == EditScope.thisOne) {
        await repo.upsertException(eventId: event.id, originalStart: occurrence.originalStart!, cancelled: true);
        ref.invalidate(occurrencesProvider);
        if (context.mounted) context.pop();
        return;
      }
    } else {
      if (!context.mounted) return;
      final ok = await confirm(context,
          title: l.deleteEventTitle, message: l.deleteEventMessage(event.title), ok: l.delete, cancel: l.cancel, danger: true);
      if (!ok) return;
    }

    var res = await repo.deleteEvent(event.id, event.version);
    if (res.status == 'conflict') {
      final names = await repo.displayNames([if (res.lastChangedBy != null) res.lastChangedBy!]);
      if (!context.mounted) return;
      final force = await confirm(context,
          title: l.deleteConflictTitle(names[res.lastChangedBy] ?? l.someone),
          message: l.deleteConflictMessage,
          ok: l.deleteAnyway,
          cancel: l.cancel,
          danger: true);
      if (!force) {
        ref.invalidate(_eventProvider(event.id));
        return;
      }
      res = await repo.deleteEvent(event.id, res.server!.version, force: true);
    }
    ref.invalidate(occurrencesProvider);
    if (context.mounted) {
      showToast(context, l.deleted);
      context.pop();
    }
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.occurrence, required this.event});

  final Occurrence occurrence;
  final EventRow event;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context).toString();
    final cal = ref.watch(currentCalendarProvider);
    final ids = [event.createdBy, event.updatedBy].whereType<String>().join(',');
    final names = ref.watch(_namesProvider(ids)).valueOrNull ?? const {};
    final repeat = repeatFromRule(event.rrule);

    return ListView(
      padding: const EdgeInsets.only(bottom: 40),
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Washi.rule))),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (cal != null) CalendarTag(cal.name),
              const SizedBox(height: 10),
              Text(occurrence.title, style: t.headlineMedium),
              const SizedBox(height: 10),
              Text(
                formatOccurrenceTime(occurrence, locale, l),
                style: const TextStyle(fontSize: 15, height: 1.5),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            children: [
              if (event.location != null) InfoRow(label: l.location, child: Text(event.location!)),
              if (repeat != Repeat.none) InfoRow(label: l.repeat, child: Text(repeatLabel(repeat, l))),
              if (event.notes != null)
                InfoRow(
                  label: l.notes,
                  alignTop: true,
                  child: Text(event.notes!, style: const TextStyle(height: 1.5)),
                ),
            ],
          ),
        ),
        const SizedBox(height: 32),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: DefaultTextStyle.merge(
            style: const TextStyle(fontSize: 12, color: Washi.inkMuted, height: 1.7),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (event.createdAt != null)
                  Text(l.createdBy(names[event.createdBy] ?? l.someone, DateFormat.MMMd(locale).format(event.createdAt!))),
                if (event.version > 1)
                  Text(l.lastEditedBy(
                    names[event.updatedBy] ?? l.someone,
                    DateFormat.MMMd(locale).add_Hm().format(event.updatedAt),
                  )),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
