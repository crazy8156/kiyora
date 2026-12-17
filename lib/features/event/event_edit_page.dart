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
import 'conflict_sheet.dart';
import 'event_format.dart';

enum EditScope { thisOne, all }

class EditArgs {
  EditArgs({this.event, this.occurrence, this.scope = EditScope.all, this.initialDay});

  /// null = 新增
  final EventRow? event;
  final Occurrence? occurrence;
  final EditScope scope;
  final DateTime? initialDay;
}

class EventEditPage extends ConsumerStatefulWidget {
  const EventEditPage({super.key, required this.args});

  final EditArgs args;

  @override
  ConsumerState<EventEditPage> createState() => _EventEditPageState();
}

class _EventEditPageState extends ConsumerState<EventEditPage> {
  late final TextEditingController _title;
  late final TextEditingController _location;
  late final TextEditingController _notes;
  late bool _allDay;
  late DateTime _start;
  late DateTime _end;
  late Repeat _repeat;
  bool _saving = false;

  bool get _isNew => widget.args.event == null;
  bool get _onlyThis => widget.args.scope == EditScope.thisOne;

  @override
  void initState() {
    super.initState();
    final e = widget.args.event;
    final o = widget.args.occurrence;
    if (e == null) {
      final day = widget.args.initialDay ?? today;
      final now = DateTime.now();
      // 今天就從下一個整點開始，其他天從早上 9 點
      final hour = DateUtils.isSameDay(day, now) ? (now.hour + 1).clamp(0, 23) : 9;
      _start = DateTime(day.year, day.month, day.day, hour);
      _end = _start.add(const Duration(hours: 1));
      _allDay = false;
      _repeat = Repeat.none;
    } else {
      // 編輯重複行程的「這一次」時，以這一次的時間為準
      _start = _onlyThis && o != null ? o.start : e.start;
      _end = _onlyThis && o != null ? o.end : e.end;
      _allDay = e.allDay;
      _repeat = repeatFromRule(e.rrule);
    }
    _title = TextEditingController(text: _onlyThis ? o?.title : e?.title);
    _location = TextEditingController(text: e?.location);
    _notes = TextEditingController(text: e?.notes);
  }

  @override
  void dispose() {
    _title.dispose();
    _location.dispose();
    _notes.dispose();
    super.dispose();
  }

  EventDraft get _draft => EventDraft(
        title: _title.text.trim(),
        allDay: _allDay,
        start: _allDay ? DateUtils.dateOnly(_start) : _start,
        end: _allDay ? DateUtils.dateOnly(_end) : _end,
        location: _location.text,
        notes: _notes.text,
        repeat: _repeat,
      );

  Future<void> _pickDate(bool isStart) async {
    final current = isStart ? _start : _end;
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    setState(() {
      final next = DateTime(picked.year, picked.month, picked.day, current.hour, current.minute);
      if (isStart) {
        final length = _end.difference(_start);
        _start = next;
        _end = next.add(length); // 改開始時保持長度
      } else {
        _end = next.isBefore(_start) ? _start : next;
      }
    });
  }

  Future<void> _pickTime(bool isStart) async {
    final current = isStart ? _start : _end;
    final picked = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(current));
    if (picked == null) return;
    setState(() {
      final next = DateTime(current.year, current.month, current.day, picked.hour, picked.minute);
      if (isStart) {
        final length = _end.difference(_start);
        _start = next;
        _end = next.add(length);
      } else {
        _end = next.isBefore(_start) ? _start.add(const Duration(hours: 1)) : next;
      }
    });
  }

  Future<void> _pickRepeat() async {
    final l = AppLocalizations.of(context);
    final picked = await pickFromSheet<Repeat>(
      context,
      title: l.repeat,
      selected: _repeat,
      options: [for (final r in Repeat.values) (r, repeatLabel(r, l))],
    );
    if (picked != null) setState(() => _repeat = picked);
  }

  Future<void> _save() async {
    final l = AppLocalizations.of(context);
    if (_title.text.trim().isEmpty) {
      showToast(context, l.titleRequired);
      return;
    }
    final cal = ref.read(currentCalendarProvider);
    if (cal == null) return;
    final repo = ref.read(repoProvider);
    setState(() => _saving = true);
    try {
      final draft = _draft;
      final e = widget.args.event;

      if (e == null) {
        await repo.insertEvent(cal.id, draft);
        return _done();
      }

      if (_onlyThis) {
        await repo.upsertException(
          eventId: e.id,
          originalStart: widget.args.occurrence!.originalStart!,
          title: draft.title,
          start: draft.start,
          end: draft.allDay ? draft.end.add(const Duration(hours: 23, minutes: 59)) : draft.end,
        );
        return _done();
      }

      final changes = draft.diff(e);
      if (changes.isEmpty) return _done();

      var res = await repo.updateEvent(e.id, e.version, changes);

      if (res.status == 'deleted') {
        if (!mounted) return;
        final restore = await confirm(context,
            title: l.deletedWhileEditingTitle, message: l.deletedWhileEditingMessage, ok: l.restoreAndApply, cancel: l.discard);
        if (!restore) return _done();
        final restored = await repo.restoreEvent(e.id);
        res = await repo.updateEvent(e.id, restored.server!.version, changes);
      }

      if (res.status == 'conflict') {
        final names = await repo.displayNames([if (res.lastChangedBy != null) res.lastChangedBy!]);
        if (!mounted) return;
        final other = names[res.lastChangedBy] ?? l.someone;
        final mins = res.lastChangedAt == null ? 0 : DateTime.now().difference(res.lastChangedAt!).inMinutes;
        final choice = await showConflictSheet(
          context,
          result: res,
          myChanges: changes,
          otherName: other,
          minutesAgo: mins < 1 ? l.justNow : l.minutesAgo(mins),
        );
        if (choice == ConflictChoice.mine) {
          res = await repo.updateEvent(e.id, res.server!.version, changes, force: true);
        } else {
          return _done(); // 用對方的版本：不需要再呼叫 RPC
        }
      }

      if (res.status == 'merged' && mounted) showToast(context, l.mergedToast);
      return _done();
    } catch (err) {
      if (mounted) showToast(context, l.saveFailed('$err'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _done() {
    ref.invalidate(occurrencesProvider);
    if (mounted) context.pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toString();
    final date = DateFormat.MMMEd(locale);
    final hm = DateFormat.Hm(locale);
    final cal = ref.watch(currentCalendarProvider);

    return Scaffold(
      appBar: AppBar(
        leadingWidth: 72,
        leading: TextButton(
          onPressed: () => context.pop(false),
          child: Text(l.cancel, style: const TextStyle(color: Washi.inkMuted, fontSize: 15)),
        ),
        centerTitle: true,
        title: Text(
          _isNew ? l.newEvent : (_onlyThis ? l.editThisOccurrence : l.editEvent),
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size(64, 36),
                padding: const EdgeInsets.symmetric(horizontal: 18),
                shape: const StadiumBorder(),
              ),
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Text(l.save),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 40),
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Washi.rule))),
            child: TextField(
              controller: _title,
              autofocus: _isNew,
              textInputAction: TextInputAction.next,
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontSize: 24),
              decoration: InputDecoration(
                hintText: l.titleHint,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              children: [
                if (cal != null) InfoRow(label: l.calendarBook, child: CalendarTag(cal.name)),
                if (!_onlyThis)
                  InfoRow(
                    label: l.allDay,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Switch(
                        value: _allDay,
                        activeTrackColor: Washi.aizome,
                        onChanged: (v) => setState(() {
                          _allDay = v;
                          if (v) _end = DateUtils.dateOnly(_end).isBefore(DateUtils.dateOnly(_start)) ? _start : _end;
                        }),
                      ),
                    ),
                  ),
                InfoRow(
                  label: l.start,
                  child: _DateTimeChips(
                    date: date.format(_start),
                    time: _allDay ? null : hm.format(_start),
                    onDate: () => _pickDate(true),
                    onTime: () => _pickTime(true),
                  ),
                ),
                InfoRow(
                  label: l.end,
                  child: _DateTimeChips(
                    date: date.format(_end),
                    time: _allDay ? null : hm.format(_end),
                    onDate: () => _pickDate(false),
                    onTime: () => _pickTime(false),
                  ),
                ),
                if (!_onlyThis) ...[
                  InfoRow(label: l.repeat, onTap: _pickRepeat, child: Text(repeatLabel(_repeat, l))),
                  InfoRow(
                    label: l.location,
                    child: TextField(
                      controller: _location,
                      decoration: _plain(l.locationHint),
                    ),
                  ),
                  InfoRow(
                    label: l.notes,
                    alignTop: true,
                    child: TextField(
                      controller: _notes,
                      minLines: 2,
                      maxLines: 6,
                      decoration: _plain(l.notesHint),
                    ),
                  ),
                ] else
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text(l.onlyThisHint, style: const TextStyle(fontSize: 12, color: Washi.inkMuted)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _plain(String hint) => InputDecoration(
        hintText: hint,
        isDense: true,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        filled: false,
        contentPadding: EdgeInsets.zero,
      );
}

class _DateTimeChips extends StatelessWidget {
  const _DateTimeChips({required this.date, required this.time, required this.onDate, required this.onTime});

  final String date;
  final String? time;
  final VoidCallback onDate;
  final VoidCallback onTime;

  @override
  Widget build(BuildContext context) => Wrap(
        alignment: WrapAlignment.end,
        spacing: 8,
        children: [
          _chip(date, onDate),
          if (time != null) _chip(time!, onTime),
        ],
      );

  Widget _chip(String text, VoidCallback onTap) => Material(
        color: Washi.paperDeep,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Text(text, style: const TextStyle(fontSize: 14)),
          ),
        ),
      );
}
