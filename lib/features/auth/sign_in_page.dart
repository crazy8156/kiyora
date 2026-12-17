import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/supabase.dart';
import '../../l10n/app_localizations.dart';
import '../../theme/washi_theme.dart';

/// V1 開發用：Email + 密碼。Apple／Google 登入等上架前再接。
/// 本機 Supabase 預設不寄確認信，註冊完就能直接登入。
class SignInPage extends StatefulWidget {
  const SignInPage({super.key});

  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;
  String? _notice;

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await action();
    } on AuthException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final l = AppLocalizations.of(context);
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 80, 24, 24),
          children: [
            Text(l.appTitle, style: t.headlineMedium?.copyWith(fontSize: 36)),
            const SizedBox(height: 8),
            Text(l.tagline, style: t.bodyMedium?.copyWith(color: Washi.inkMuted)),
            const SizedBox(height: 40),
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              decoration: InputDecoration(labelText: l.email),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _password,
              obscureText: true,
              autofillHints: const [AutofillHints.password],
              decoration: InputDecoration(labelText: l.passwordHint),
            ),
            if (_notice != null) ...[
              const SizedBox(height: 12),
              Text(_notice!, style: t.bodySmall?.copyWith(color: Washi.aizome)),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: t.bodySmall?.copyWith(color: Washi.shu)),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _busy
                  ? null
                  : () => _run(() => supa.auth.signInWithPassword(
                        email: _email.text.trim(),
                        password: _password.text,
                      )),
              child: Text(l.signIn),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                        final email = _email.text.trim();
                        final res = await supa.auth.signUp(email: email, password: _password.text);
                        // 專案開著 Confirm email 時不會有 session，要提示去收信
                        if (res.session == null && mounted) {
                          setState(() => _notice = l.checkEmail(email));
                        }
                      }),
              child: Text(l.signUpPrompt),
            ),
          ],
        ),
      ),
    );
  }
}
