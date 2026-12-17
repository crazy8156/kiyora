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
      // V1 只上架台灣：固定繁體中文。之後開放其他地區時拿掉 locale，改跟系統語言。
      locale: const Locale('zh', 'TW'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
    );
  }
}
