import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repository.dart';
import '../../l10n/app_localizations.dart';
import '../../theme/washi_theme.dart';
import '../../widgets/common.dart';

/// 對應設計畫布「日曆本成員」
class MembersPage extends ConsumerWidget {
  const MembersPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    final cal = ref.watch(currentCalendarProvider);
    if (cal == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));

    final members = ref.watch(membersProvider(cal.id));
    final colors = ref.watch(memberColorsProvider(cal.id));

    return Scaffold(
      appBar: PageHeader(actions: [
        if (cal.isOwner && !cal.isPrivate)
          IconButton(
            tooltip: l.rename,
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => _rename(context, ref, cal),
          ),
      ]),
      body: members.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(l.loadFailed('$e'), style: const TextStyle(color: Washi.shu))),
        data: (list) => ListView(
          padding: const EdgeInsets.only(bottom: 40),
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 20),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Washi.rule))),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CalendarTag(l.calendarBook),
                  const SizedBox(height: 6),
                  Text(cal.name, style: t.headlineMedium),
                  const SizedBox(height: 6),
                  Text(l.memberCount(list.length, 10), style: const TextStyle(fontSize: 13, color: Washi.inkMuted)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                children: [
                  for (final m in list)
                    _MemberRow(
                      member: m,
                      color: colorFor(colors, m.userId).$1,
                      manageable: cal.isOwner && !m.isMe && m.role != Role.owner,
                      onRole: (r) async {
                        await ref.read(repoProvider).setRole(cal.id, m.userId, r);
                        ref.invalidate(membersProvider(cal.id));
                      },
                      onRemove: () async {
                        final ok = await confirm(context,
                            title: l.removeMemberTitle(m.displayName),
                            message: l.removeMemberMessage,
                            ok: l.remove,
                            cancel: l.cancel,
                            danger: true);
                        if (!ok) return;
                        await ref.read(repoProvider).removeMember(cal.id, m.userId);
                        ref.invalidate(membersProvider(cal.id));
                      },
                    ),
                  if (cal.isOwner && !cal.isPrivate)
                    InkWell(
                      onTap: () => context.push('/invite'),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Washi.rule))),
                        child: Row(
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: const Color(0xFFA8A196)),
                              ),
                              child: const Icon(Icons.add, size: 18),
                            ),
                            const SizedBox(width: 12),
                            Text(l.inviteMembers, style: const TextStyle(fontSize: 15)),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (cal.isPrivate)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
                child: Text(l.privateCalendarHint, style: const TextStyle(fontSize: 12, height: 1.6, color: Washi.inkMuted)),
              )
            else ...[
              const SizedBox(height: 48),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (cal.isOwner)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(l.ownerLeaveHint, style: const TextStyle(fontSize: 12, height: 1.6, color: Washi.inkMuted)),
                      ),
                    OutlineAction(label: l.leaveCalendar, danger: true, onPressed: () => _leave(context, ref, cal, list)),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _rename(BuildContext context, WidgetRef ref, CalendarBook cal) async {
    final l = AppLocalizations.of(context);
    final name = await promptText(context, title: l.rename, initial: cal.name, ok: l.save, cancel: l.cancel);
    if (name == null || name.trim().isEmpty) return;
    await ref.read(repoProvider).renameCalendar(cal.id, name.trim());
    ref.invalidate(calendarsProvider);
  }

  Future<void> _leave(BuildContext context, WidgetRef ref, CalendarBook cal, List<Member> members) async {
    final l = AppLocalizations.of(context);
    String? successor;
    final others = members.where((m) => !m.isMe).toList();

    if (cal.isOwner && others.isNotEmpty) {
      // owner 可以指定接手的人；不選就照規則自動決定
      final picked = await pickFromSheet<String>(
        context,
        title: l.pickSuccessorTitle,
        options: [
          ('', l.pickSuccessorAuto),
          for (final m in others) (m.userId, '${m.displayName}（${roleLabel(m.role, l)}）'),
        ],
      );
      if (picked == null) return;
      successor = picked.isEmpty ? null : picked;
    } else {
      if (!context.mounted) return;
      final ok = await confirm(context,
          title: l.leaveCalendarTitle(cal.name),
          message: cal.isOwner ? l.leaveLastMemberMessage : l.leaveMessage,
          ok: l.leave,
          cancel: l.cancel,
          danger: true);
      if (!ok) return;
    }

    await ref.read(repoProvider).leaveCalendar(cal.id, successor: successor);
    ref.read(currentCalendarIdProvider.notifier).state = null;
    refreshCalendarData(ref);
    if (context.mounted) context.go('/');
  }
}

String roleLabel(Role r, AppLocalizations l) => switch (r) {
      Role.owner => l.roleOwner,
      Role.editor => l.roleEditor,
      Role.viewer => l.roleViewer,
    };

class _MemberRow extends StatelessWidget {
  const _MemberRow({
    required this.member,
    required this.color,
    required this.manageable,
    required this.onRole,
    required this.onRemove,
  });

  final Member member;
  final Color color;
  final bool manageable;
  final ValueChanged<Role> onRole;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toString();
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Washi.rule))),
      child: Row(
        children: [
          MemberAvatar(initial: member.initial, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(member.isMe ? l.meSuffix(member.displayName) : member.displayName, style: const TextStyle(fontSize: 15)),
                const SizedBox(height: 2),
                Text(
                  member.role == Role.owner ? l.roleOwner : l.joinedOn(DateFormat.MMMd(locale).format(member.joinedAt)),
                  style: const TextStyle(fontSize: 12, color: Washi.inkMuted),
                ),
              ],
            ),
          ),
          if (manageable)
            PopupMenuButton<String>(
              tooltip: l.changeRole,
              onSelected: (v) {
                if (v == 'remove') {
                  onRemove();
                } else {
                  onRole(roleFrom(v));
                }
              },
              itemBuilder: (_) => [
                CheckedPopupMenuItem(value: 'editor', checked: member.role == Role.editor, child: Text(l.roleEditor)),
                CheckedPopupMenuItem(value: 'viewer', checked: member.role == Role.viewer, child: Text(l.roleViewer)),
                const PopupMenuDivider(),
                PopupMenuItem(value: 'remove', child: Text(l.remove, style: const TextStyle(color: Washi.shu))),
              ],
              child: Container(
                constraints: const BoxConstraints(minHeight: 36),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(color: Washi.paperDeep, borderRadius: BorderRadius.circular(8)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(roleLabel(member.role, l), style: const TextStyle(fontSize: 13)),
                    const Icon(Icons.expand_more, size: 16),
                  ],
                ),
              ),
            )
          else
            Text(roleLabel(member.role, l), style: const TextStyle(fontSize: 13, color: Washi.inkMuted)),
        ],
      ),
    );
  }
}
