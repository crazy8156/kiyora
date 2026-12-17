import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/providers.dart';
import '../../data/repository.dart';
import '../../l10n/app_localizations.dart';
import '../../theme/washi_theme.dart';
import '../../widgets/common.dart';

/// 從貼上的文字找出 64 字元的邀請碼（可以貼整段分享訊息或連結）
String? extractToken(String text) => RegExp(r'[0-9a-f]{64}').firstMatch(text.toLowerCase())?.group(0);

class JoinPage extends ConsumerStatefulWidget {
  const JoinPage({super.key, this.initialToken});

  final String? initialToken;

  @override
  ConsumerState<JoinPage> createState() => _JoinPageState();
}

class _JoinPageState extends ConsumerState<JoinPage> {
  late final TextEditingController _code = TextEditingController(text: widget.initialToken);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final token = extractToken(data?.text ?? '');
    if (token != null) setState(() => _code.text = token);
  }

  Future<void> _join() async {
    final l = AppLocalizations.of(context);
    final token = extractToken(_code.text);
    if (token == null) {
      setState(() => _error = l.joinInvalidCode);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await ref.read(repoProvider).acceptInvitation(token);
      switch (res['status']) {
        case 'ok':
          ref.read(currentCalendarIdProvider.notifier).state = res['calendar_id'] as String;
          refreshCalendarData(ref);
          if (mounted) {
            showToast(context, res['already_member'] == true ? l.joinAlready : l.joinSuccess);
            context.go('/');
          }
        case 'limit_reached':
          setState(() => _error = l.joinFull);
        default:
          setState(() => _error = l.joinExpired);
      }
    } catch (e) {
      setState(() => _error = l.loadFailed('$e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: const PageHeader(),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 40),
        children: [
          Text(l.joinTitle, style: t.headlineMedium),
          const SizedBox(height: 6),
          Text(l.joinSubtitle, style: const TextStyle(fontSize: 13, height: 1.5, color: Washi.inkMuted)),
          const SizedBox(height: 24),
          TextField(
            controller: _code,
            minLines: 2,
            maxLines: 4,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
            decoration: InputDecoration(
              hintText: l.joinHint,
              suffixIcon: IconButton(tooltip: l.paste, icon: const Icon(Icons.content_paste), onPressed: _paste),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: const TextStyle(fontSize: 13, color: Washi.shu)),
          ],
          const SizedBox(height: 24),
          FilledButton(onPressed: _busy ? null : _join, child: Text(l.join)),
        ],
      ),
    );
  }
}
