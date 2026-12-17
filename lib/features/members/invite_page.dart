import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repository.dart';
import '../../l10n/app_localizations.dart';
import '../../theme/washi_theme.dart';
import '../../widgets/common.dart';

/// 對應設計畫布「邀請連結」
class InvitePage extends ConsumerStatefulWidget {
  const InvitePage({super.key});

  @override
  ConsumerState<InvitePage> createState() => _InvitePageState();
}

class _InvitePageState extends ConsumerState<InvitePage> {
  Role _role = Role.editor;
  Invitation? _invite;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool forceNew = false}) async {
    final cal = ref.read(currentCalendarProvider);
    if (cal == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final repo = ref.read(repoProvider);
    try {
      // 同一種權限已有有效連結就沿用，避免每次打開都多一條
      final existing = forceNew ? null : await repo.activeInvitation(cal.id, _role);
      final inv = existing ?? await repo.createInvitation(cal.id, _role);
      if (mounted) setState(() => _invite = inv);
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().contains('limit_reached')
            ? AppLocalizations.of(context).inviteLimitReached
            : AppLocalizations.of(context).loadFailed('$e'));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _revoke() async {
    final inv = _invite;
    if (inv == null) return;
    final l = AppLocalizations.of(context);
    final ok = await confirm(context,
        title: l.revokeInviteTitle, message: l.revokeInviteMessage, ok: l.revoke, cancel: l.cancel, danger: true);
    if (!ok) return;
    await ref.read(repoProvider).revokeInvitation(inv.id);
    await _load(forceNew: true);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    final cal = ref.watch(currentCalendarProvider);
    final locale = Localizations.localeOf(context).toString();
    final inv = _invite;

    return Scaffold(
      appBar: const PageHeader(),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 40),
        children: [
          Text(l.inviteTitle(cal?.name ?? ''), style: t.headlineMedium),
          const SizedBox(height: 6),
          Text(l.inviteSubtitle, style: const TextStyle(fontSize: 13, height: 1.5, color: Washi.inkMuted)),
          const SizedBox(height: 20),
          Text(l.inviteRoleLabel, style: const TextStyle(fontSize: 13, color: Washi.inkMuted)),
          const SizedBox(height: 8),
          SegmentedButton<Role>(
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(
              backgroundColor: Washi.paperDeep,
              selectedBackgroundColor: Colors.white,
              selectedForegroundColor: Washi.ink,
              side: const BorderSide(color: Washi.paperDeep),
              minimumSize: const Size.fromHeight(44),
            ),
            segments: [
              ButtonSegment(value: Role.editor, label: Text(l.roleEditor)),
              ButtonSegment(value: Role.viewer, label: Text(l.roleViewer)),
            ],
            selected: {_role},
            onSelectionChanged: (s) {
              setState(() => _role = s.first);
              _load();
            },
          ),
          const SizedBox(height: 24),
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Washi.rule),
            ),
            child: _loading
                ? const SizedBox(height: 228, child: Center(child: CircularProgressIndicator()))
                : _error != null
                    ? SizedBox(
                        height: 228,
                        child: Center(
                          child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Washi.shu)),
                        ),
                      )
                    : Column(
                        children: [
                          QrImageView(
                            data: inv!.link,
                            size: 180,
                            padding: EdgeInsets.zero,
                            eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Washi.ink),
                            dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Washi.ink),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            l.inviteMeta(inv.remaining, DateFormat.MMMd(locale).format(inv.expiresAt)),
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 12, color: Washi.inkMuted),
                          ),
                        ],
                      ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: OutlineAction(
                  label: l.copyCode,
                  icon: Icons.copy_outlined,
                  onPressed: inv == null
                      ? null
                      : () async {
                          await Clipboard.setData(ClipboardData(text: inv.token));
                          if (context.mounted) showToast(context, l.copied);
                        },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  icon: const Icon(Icons.link, size: 18),
                  label: Text(l.copyLink),
                  onPressed: inv == null
                      ? null
                      : () async {
                          await Clipboard.setData(ClipboardData(text: l.inviteShareText(cal?.name ?? '', inv.token)));
                          if (context.mounted) showToast(context, l.copied);
                        },
                ),
              ),
            ],
          ),
          const SizedBox(height: 32),
          if (inv != null)
            Center(
              child: TextButton(
                onPressed: _revoke,
                style: TextButton.styleFrom(foregroundColor: Washi.shu),
                child: Text(l.revokeInvite),
              ),
            ),
        ],
      ),
    );
  }
}
