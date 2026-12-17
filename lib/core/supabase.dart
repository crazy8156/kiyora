import 'package:supabase_flutter/supabase_flutter.dart';

/// 連線設定由 --dart-define 帶入，不寫死在程式碼裡。
/// 本機開發：
///   flutter run --dart-define=SUPABASE_URL=http://10.0.2.2:54321 --dart-define=SUPABASE_ANON_KEY=...
/// Android 模擬器連本機要用 10.0.2.2；Chrome（網頁版）用 http://127.0.0.1:54321。
const _url = String.fromEnvironment('SUPABASE_URL');
const _anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

Future<void> initSupabase() async {
  if (_url.isEmpty || _anonKey.isEmpty) {
    throw StateError('缺少 SUPABASE_URL 或 SUPABASE_ANON_KEY，請用 --dart-define 帶入（見 README）');
  }
  await Supabase.initialize(url: _url, anonKey: _anonKey);
}

SupabaseClient get supa => Supabase.instance.client;
