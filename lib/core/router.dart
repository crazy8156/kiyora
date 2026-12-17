import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/models.dart';
import '../features/auth/sign_in_page.dart';
import '../features/calendar/month_page.dart';
import '../features/event/event_detail_page.dart';
import '../features/event/event_edit_page.dart';
import '../features/holidays/holidays_page.dart';
import '../features/members/invite_page.dart';
import '../features/members/join_page.dart';
import '../features/members/members_page.dart';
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
      if (!signedIn && !atSignIn) {
        // 沒登入就點了邀請連結：登入後回到加入頁
        final from = state.uri.toString();
        return from == '/' ? '/sign-in' : '/sign-in?from=${Uri.encodeComponent(from)}';
      }
      if (signedIn && atSignIn) return state.uri.queryParameters['from'] ?? '/';
      return null;
    },
    routes: [
      GoRoute(path: '/', builder: (_, __) => const MonthPage()),
      GoRoute(path: '/sign-in', builder: (_, __) => const SignInPage()),
      GoRoute(
        path: '/event',
        builder: (_, s) => EventDetailPage(occurrence: s.extra! as Occurrence),
        redirect: (_, s) => s.extra is Occurrence ? null : '/', // 重新整理網頁時 extra 會不見
      ),
      GoRoute(
        path: '/edit',
        builder: (_, s) => EventEditPage(args: (s.extra as EditArgs?) ?? EditArgs()),
      ),
      GoRoute(path: '/members', builder: (_, __) => const MembersPage()),
      GoRoute(path: '/invite', builder: (_, __) => const InvitePage()),
      GoRoute(path: '/join', builder: (_, s) => JoinPage(initialToken: s.uri.queryParameters['token'])),
      GoRoute(path: '/holidays', builder: (_, __) => const HolidaysPage()),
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
