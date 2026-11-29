import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;

import 'firebase_options_production.dart' as production;
import 'firebase_options_staging.dart' as staging;

/// どの環境の Firebase に繋ぐか。ビルドの `--dart-define=FIREBASE_ENV=` で選ぶ。
/// 指定が無ければエミュレータ用の demo-nocsis。エミュレータに繋ぐのは main.dart (debug ビルドだけ) と e2e のテスト。
const firebaseEnvironment = String.fromEnvironment('FIREBASE_ENV');

// firebase_options_<環境>.dart は flutterfire configure が生成したもので、手で直さない。
// 生成した authDomain は *.firebaseapp.com になるので、Hosting のドメインで認証を終えるようにここで上書きする。
final firebaseOptions = switch (firebaseEnvironment) {
  'production' => production.DefaultFirebaseOptions.web.copyWith(
    authDomain: 'nocsis.app',
  ),
  'staging' => staging.DefaultFirebaseOptions.web.copyWith(
    authDomain: 'stg.nocsis.app',
  ),
  '' => const FirebaseOptions(
    apiKey: 'demo',
    appId: '1:000000000000:web:0000000000000000',
    messagingSenderId: '000000000000',
    projectId: 'demo-nocsis',
    authDomain: 'localhost',
  ),
  _ => throw UnsupportedError('FIREBASE_ENV=$firebaseEnvironment の設定はありません'),
};
