import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'core/router.dart';
import 'l10n/app_localizations.dart';
import 'core/supabase.dart';
import 'theme/washi_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting();
  await initSupabase();
  runApp(const ProviderScope(child: KiyoraApp()));
}

class KiyoraApp extends ConsumerWidget {
  const KiyoraApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      onGenerateTitle: (c) => AppLocalizations.of(c).appTitle,
      debugShowCheckedModeBanner: false,
      theme: WashiTheme.light(),
      routerConfig: ref.watch(routerProvider),
      // 網頁版與平板：內容最寬 520px 置中，像一本手帳；手機不受影響
      builder: (context, child) => ColoredBox(
        color: Washi.paper,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: child,
          ),
        ),
      ),
      // V1 只上架台灣：固定繁體中文。之後開放其他地區時拿掉 locale，改跟系統語言。
      locale: const Locale('zh', 'TW'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
    );
  }
}
