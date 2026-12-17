import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/auth/sign_in_page.dart';
import '../features/calendar/month_page.dart';
import 'supabase.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = _AuthRefresh();
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: '/',
    refreshListenable: refresh,
    redirect: (context, state) {
      final signedIn = supa.auth.currentSession != null;
      final atSignIn = state.matchedLocation == '/sign-in';
      if (!signedIn && !atSignIn) return '/sign-in';
      if (signedIn && atSignIn) return '/';
      return null;
    },
    routes: [
      GoRoute(path: '/', builder: (_, __) => const MonthPage()),
      GoRoute(path: '/sign-in', builder: (_, __) => const SignInPage()),
    ],
  );
});

/// 登入狀態改變時讓 GoRouter 重新跑 redirect。
class _AuthRefresh extends ChangeNotifier {
  _AuthRefresh() {
    _sub = supa.auth.onAuthStateChange.listen((_) => notifyListeners());
  }
  late final StreamSubscription _sub;

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}
