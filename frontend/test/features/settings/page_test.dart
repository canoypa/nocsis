import 'dart:async';

import 'package:chopper/chopper.dart' as chopper;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:mock_exceptions/mock_exceptions.dart';
import 'package:mocktail/mocktail.dart' show any, when;
import 'package:nocsis/features/settings/google_account_token_provider.dart';
import 'package:nocsis/features/settings/page.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/firebase.dart';
import 'package:nocsis/routes/router.dart';

import '../../helpers/mock_api_client.dart';

class _Provider extends Fake implements UserInfo {
  @override
  final String providerId;

  @override
  final String? email;

  _Provider(this.providerId, {this.email});
}

class _IdToken extends Fake implements IdTokenResult {
  @override
  final DateTime authTime;

  @override
  String get signInProvider => 'google.com';

  @override
  Map<String, dynamic>? get claims => null;

  _IdToken(this.authTime);
}

/// 再認証を求める時間よりずっと前
final _longAgo = DateTime(2020);

MockUser googleUser({List<UserInfo> extra = const []}) => MockUser(
  email: 'taro@example.com',
  providerData: [
    _Provider('google.com', email: 'taro.google@example.com'),
    ...extra,
  ],
  idTokenResult: _IdToken(_longAgo),
);

MockUser userFailingPasswordUpdate(String code) {
  final user = googleUser();
  whenCalling(Invocation.method(#updatePassword, [anything]))
      .on(user)
      .thenThrow(FirebaseAuthException(code: code));
  return user;
}

/// Google での再認証を失敗させる。MockUser は reauthenticateWithPopup を持たない
// MockUser が immutable の印を持ちながら可変の項目を持っているため
// ignore: must_be_immutable
class _PopupFailingUser extends MockUser {
  final String code;

  _PopupFailingUser(this.code)
    : super(
        email: 'taro@example.com',
        providerData: [
          _Provider('google.com', email: 'taro.google@example.com'),
        ],
      );

  @override
  Future<UserCredential> reauthenticateWithPopup(AuthProvider provider) =>
      Future.error(FirebaseAuthException(code: code));
}

/// Google での再認証に渡したプロバイダーを残す。MockUser は reauthenticateWithPopup を持たない
// ignore: must_be_immutable
class _PopupRecordingUser extends MockUser {
  final providers = <GoogleAuthProvider>[];

  _PopupRecordingUser()
    : super(
        email: 'taro@example.com',
        providerData: [
          _Provider('google.com', email: 'taro.google@example.com'),
        ],
      );

  @override
  Future<UserCredential> reauthenticateWithPopup(AuthProvider provider) {
    providers.add(provider as GoogleAuthProvider);
    return Future.error(FirebaseAuthException(code: 'popup-closed-by-user'));
  }
}

/// 想定していない失敗はエラーとして集めるために投げ直されるので、押したときに出たエラーを返す
Future<List<Object>> tapCollectingErrors(
  WidgetTester tester,
  Finder finder,
) async {
  final errors = <Object>[];
  await runZonedGuarded(() async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }, (error, _) => errors.add(error));
  return errors;
}

/// 設定の画面とダイアログのルートだけを持つルーター
GoRouter settingsRouter() {
  GoRoute dialog(String path, GoRouteData Function() route) => GoRoute(
    path: path,
    parentNavigatorKey: rootNavigatorKey,
    pageBuilder: (context, state) => route().buildPage(context, state),
  );

  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/groups/g1/settings',
    routes: [
      GoRoute(
        path: '/groups/:groupId/settings',
        builder: (context, state) => const Scaffold(body: SettingsTopPage()),
        routes: [
          dialog(
            ChangeEmailDialogRoute.path,
            () => const ChangeEmailDialogRoute('g1'),
          ),
          dialog(
            ChangePasswordDialogRoute.path,
            () => const ChangePasswordDialogRoute('g1'),
          ),
          dialog(
            ReplaceGoogleAccountDialogRoute.path,
            () => const ReplaceGoogleAccountDialogRoute('g1'),
          ),
        ],
      ),
      GoRoute(
        path: ReauthenticationPageRoute.path,
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) =>
            const ReauthenticationPageRoute().buildPage(context, state),
      ),
    ],
  );
}

void main() {
  Future<void> pumpSettings(
    WidgetTester tester,
    MockUser user, {
    double width = 1280,
    Future<String?> Function()? pickGoogleAccountToken,
    List<Override> overrides = const [],
    MockFirebaseAuth? auth,
  }) async {
    tester.view.physicalSize = Size(width, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          firebaseAuthProvider.overrideWithValue(
            auth ?? MockFirebaseAuth(signedIn: true, mockUser: user),
          ),
          pickGoogleAccountTokenProvider.overrideWithValue(
            pickGoogleAccountToken ?? () async => null,
          ),
          ...overrides,
        ],
        child: MaterialApp.router(routerConfig: settingsRouter()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('メールアドレスと連携している Google アカウントを出す', (tester) async {
    await pumpSettings(tester, googleUser());

    expect(find.text('taro@example.com'), findsOneWidget);
    expect(find.text('taro.google@example.com'), findsOneWidget);
  });

  testWidgets('スマホの幅ではボタンを見出しの下に回し、はみ出さない', (tester) async {
    await pumpSettings(tester, googleUser(), width: 360);

    expect(tester.takeException(), isNull);
    for (final (label, button) in [
      ('メールアドレス', '変更する'),
      ('Google', '別アカウントと連携する'),
      ('パスワード', '設定する'),
    ]) {
      expect(
        tester.getTopLeft(find.text(button)).dy,
        greaterThan(tester.getBottomLeft(find.text(label)).dy),
        reason: label,
      );
    }
  });

  testWidgets('ログアウトしても、ログインの画面に移るまで落ちない', (tester) async {
    final user = googleUser();
    final auth = MockFirebaseAuth(signedIn: true, mockUser: user);
    await pumpSettings(tester, user, auth: auth);

    await auth.signOut();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('taro@example.com'), findsNothing);
  });

  testWidgets('ログイン方法は Google、パスワードの順に並べる', (tester) async {
    await pumpSettings(tester, googleUser());

    expect(
      tester.getTopLeft(find.text('Google')).dy,
      lessThan(tester.getTopLeft(find.text('パスワード')).dy),
    );
  });

  Finder passwordRowButton(String label) => find.descendant(
    of: find.ancestor(of: find.text('パスワード'), matching: find.byType(Row)),
    matching: find.text(label),
  );

  testWidgets('パスワードが無いときは「設定する」を出す', (tester) async {
    await pumpSettings(tester, googleUser());

    expect(passwordRowButton('設定する'), findsOneWidget);
  });

  testWidgets('パスワードがあるときは「変更する」を出す', (tester) async {
    await pumpSettings(tester, googleUser(extra: [_Provider('password')]));

    expect(passwordRowButton('変更する'), findsOneWidget);
  });

  testWidgets('新しいメールアドレスを入れて送信すると、そのアドレスに確認メールを送り、送ったことを伝える', (tester) async {
    final user = googleUser();
    whenCalling(
      Invocation.method(#verifyBeforeUpdateEmail, [
        isNot('new@example.com'),
        anything,
      ]),
    ).on(user).thenThrow(FirebaseAuthException(code: 'invalid-email'));
    await pumpSettings(tester, user);

    await tester.tap(find.text('変更する'));
    await tester.pumpAndSettle();
    expect(find.text('メールアドレスを変更する'), findsWidgets);

    await tester.enterText(find.byType(TextField), 'new@example.com');

    await tester.pump();
    await tester.tap(find.text('送信'));
    await tester.pumpAndSettle();

    expect(find.text('確認メールを送信しました'), findsOneWidget);
    expect(find.textContaining('new@example.com 宛てのメール'), findsOneWidget);

    await tester.tap(find.text('閉じる'));
    await tester.pumpAndSettle();

    expect(find.text('確認メールを送信しました'), findsNothing);
  });

  group('メールアドレスを変更する', () {
    Future<void> submit(
      WidgetTester tester,
      MockUser user,
      String email,
    ) async {
      await pumpSettings(tester, user);
      await tester.tap(find.text('変更する'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), email);
      await tester.pump();
    }

    MockUser userFailingEmailUpdate(String code) {
      final user = googleUser();
      whenCalling(
        Invocation.method(#verifyBeforeUpdateEmail, [anything, anything]),
      ).on(user).thenThrow(FirebaseAuthException(code: code));
      return user;
    }

    bool canSend(WidgetTester tester) => tester
        .widget<TextButton>(find.widgetWithText(TextButton, '送信'))
        .enabled;

    for (final email in ['', 'taro', 'taro@', '@example.com']) {
      testWidgets('「$email」のうちは、送信を押せない', (tester) async {
        await submit(tester, googleUser(), email);

        expect(canSend(tester), isFalse);
      });
    }

    testWidgets('@ の前後に文字が入ると、送信を押せる', (tester) async {
      await submit(tester, googleUser(), 'taro@example.com');

      expect(canSend(tester), isTrue);
    });

    testWidgets('形式の違うアドレスは、入力欄に形式が違うと出す', (tester) async {
      await submit(
        tester,
        userFailingEmailUpdate('invalid-email'),
        'taro@example..com',
      );

      final errors = await tapCollectingErrors(tester, find.text('送信'));

      expect(
        find.widgetWithText(TextField, 'メールアドレスの形式が正しくありません。'),
        findsOneWidget,
      );
      expect(errors, isEmpty);
    });

    testWidgets('すでに使われているアドレスでも、確認のメールを送ったときと同じに見せる', (tester) async {
      await submit(
        tester,
        userFailingEmailUpdate('email-already-in-use'),
        'hanako@example.com',
      );

      final errors = await tapCollectingErrors(tester, find.text('送信'));

      expect(find.text('確認メールを送信しました'), findsOneWidget);
      expect(errors, isEmpty);
    });

    testWidgets('想定していない失敗では、変更できなかったと伝え、エラーとして集める', (tester) async {
      await submit(
        tester,
        userFailingEmailUpdate('network-request-failed'),
        'hanako@example.com',
      );

      final errors = await tapCollectingErrors(tester, find.text('送信'));

      expect(
        find.text('確認メールを送信できませんでした。しばらくしてからもう一度お試しください。'),
        findsOneWidget,
      );
      expect(errors, [isA<FirebaseAuthException>()]);
    });
  });

  group('パスワードを設定する', () {
    Future<void> openDialog(WidgetTester tester, MockUser user) async {
      await pumpSettings(tester, user);
      await tester.tap(find.text('設定する'));
      await tester.pumpAndSettle();
    }

    Finder submit() => find.widgetWithText(TextButton, '設定');

    testWidgets('空のうちは、設定を押せない', (tester) async {
      await openDialog(tester, googleUser());

      expect(tester.widget<TextButton>(submit()).enabled, isFalse);
    });

    testWidgets('弱いパスワードは、弱すぎると伝える', (tester) async {
      await openDialog(tester, userFailingPasswordUpdate('weak-password'));

      await tester.enterText(find.byType(TextField), '123');

      await tester.pump();
      await tester.tap(submit());
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextField, 'パスワードが弱すぎます。'), findsOneWidget);
    });

    testWidgets('最近ログインしていないときは、もう一度ログインを求める', (tester) async {
      await openDialog(
        tester,
        userFailingPasswordUpdate('requires-recent-login'),
      );

      await tester.enterText(find.byType(TextField), 'a-strong-password');

      await tester.pump();
      await tester.tap(submit());
      await tester.pumpAndSettle();

      expect(find.text('本人確認'), findsOneWidget);
    });

    testWidgets('想定していない失敗では、設定できなかったと伝え、エラーとして集める', (tester) async {
      await openDialog(
        tester,
        userFailingPasswordUpdate('network-request-failed'),
      );

      await tester.enterText(find.byType(TextField), 'a-strong-password');

      await tester.pump();
      final errors = await tapCollectingErrors(tester, submit());

      expect(
        find.text('パスワードを設定できませんでした。しばらくしてからもう一度お試しください。'),
        findsOneWidget,
      );
      expect(errors, [isA<FirebaseAuthException>()]);
    });

    testWidgets('設定できなかったと伝えたあと、入力を変えたら、その知らせを消す', (tester) async {
      await openDialog(
        tester,
        userFailingPasswordUpdate('network-request-failed'),
      );
      await tester.enterText(find.byType(TextField), 'a-strong-password');
      await tester.pump();
      await tapCollectingErrors(tester, submit());

      await tester.enterText(find.byType(TextField), 'another-password');
      await tester.pump();

      expect(find.textContaining('パスワードを設定できませんでした。'), findsNothing);
    });

    testWidgets('入力したパスワードを設定できたら、ダイアログが閉じる', (tester) async {
      final user = googleUser();
      whenCalling(
        Invocation.method(#updatePassword, [isNot('a-strong-password')]),
      ).on(user).thenThrow(FirebaseAuthException(code: 'internal-error'));
      await openDialog(tester, user);

      await tester.enterText(find.byType(TextField), 'a-strong-password');

      await tester.pump();
      await tester.tap(submit());
      await tester.pumpAndSettle();

      expect(find.text('パスワードを設定する'), findsNothing);
    });
  });

  testWidgets('最近ログインしていないときに別アカウントと連携しようとすると、先にもう一度ログインを求める', (tester) async {
    await pumpSettings(tester, googleUser());

    await tester.tap(find.text('別アカウントと連携する'));
    await tester.pumpAndSettle();

    expect(find.text('本人確認'), findsOneWidget);
  });

  testWidgets('端末の時計が進んでいても、別アカウントと連携するときにもう一度ログインしたら、アカウントを選べる', (
    tester,
  ) async {
    // ID トークンのログイン時刻が端末の今よりずっと前なのは、端末の時計が進んでいるのと同じ
    var picked = 0;
    await pumpSettings(
      tester,
      googleUser(),
      pickGoogleAccountToken: () async {
        picked++;
        return null;
      },
    );
    await tester.tap(find.text('別アカウントと連携する'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'パスワード'), 'password');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'ログイン'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('アカウントを選択'));
    await tester.pumpAndSettle();

    expect(picked, 1);
    expect(find.text('本人確認'), findsNothing);
  });

  testWidgets('別アカウントと連携するときにもう一度ログインせずに戻ると、アカウントを選ぶ前にまたログインを求める', (
    tester,
  ) async {
    var picked = 0;
    await pumpSettings(
      tester,
      googleUser(),
      pickGoogleAccountToken: () async {
        picked++;
        return null;
      },
    );
    await tester.tap(find.text('別アカウントと連携する'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('戻る'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('アカウントを選択'));
    await tester.pumpAndSettle();

    expect(picked, 0);
    expect(find.text('本人確認'), findsOneWidget);
  });

  testWidgets('別アカウントとの連携で通信に失敗すると、変更できなかったと伝え、エラーとして集める', (tester) async {
    final user = MockUser(
      email: 'taro@example.com',
      providerData: [_Provider('google.com', email: 'taro.google@example.com')],
      idTokenResult: _IdToken(DateTime.now()),
    );
    await pumpSettings(
      tester,
      user,
      pickGoogleAccountToken: () async => 'access-token',
      overrides: [
        apiClientProvider.overrideWith(
          (ref) => Future.error(Exception('offline')),
        ),
      ],
    );

    final errors = await tapCollectingErrors(tester, find.text('別アカウントと連携する'));

    expect(find.text('連携を変更できませんでした。'), findsOneWidget);
    expect(errors, hasLength(1));
  });

  testWidgets('連携に失敗したあとに「もう一度」で変更できたら、失敗を消して変更したと伝える', (tester) async {
    final user = MockUser(
      email: 'taro@example.com',
      providerData: [_Provider('google.com', email: 'taro.google@example.com')],
      idTokenResult: _IdToken(DateTime.now()),
    );
    final api = MockApi();
    final statuses = [409, 200];
    when(() => api.apiV1MeGoogleAccountPut(body: any(named: 'body')))
        .thenAnswer(
          (_) async => chopper.Response(
            http.Response(
              '{"code":"linked-to-another-user"}',
              statuses.removeAt(0),
            ),
            null,
          ),
        );
    await pumpSettings(
      tester,
      user,
      pickGoogleAccountToken: () async => 'access-token',
      overrides: [apiClientProvider.overrideWith((ref) async => api)],
    );
    await tester.tap(find.text('別アカウントと連携する'));
    await tester.pumpAndSettle();
    expect(find.text('この Google アカウントはすでに別のユーザーと連携されています。'), findsOneWidget);

    await tester.tap(find.text('もう一度'));
    await tester.pumpAndSettle();

    expect(find.text('この Google アカウントはすでに別のユーザーと連携されています。'), findsNothing);
    expect(find.text('Google の連携を変更しました。'), findsOneWidget);
  });

  group('もう一度ログインする', () {
    Future<void> openReauthentication(
      WidgetTester tester,
      MockUser user,
    ) async {
      whenCalling(Invocation.method(#updatePassword, [anything]))
          .on(user)
          .thenThrow(FirebaseAuthException(code: 'requires-recent-login'));
      await pumpSettings(tester, user);
      await tester.tap(find.text('設定する'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'a-strong-password');
      await tester.pump();
      await tester.tap(find.widgetWithText(TextButton, '設定'));
      await tester.pumpAndSettle();
    }

    MockUser userFailingReauthentication(String code) {
      final user = googleUser();
      whenCalling(Invocation.method(#reauthenticateWithCredential, [anything]))
          .on(user)
          .thenThrow(FirebaseAuthException(code: code));
      return user;
    }

    Future<List<Object>> passwordLogin(WidgetTester tester) async {
      await tester.enterText(find.widgetWithText(TextField, 'パスワード'), 'wrong');
      await tester.pump();
      return tapCollectingErrors(
        tester,
        find.widgetWithText(FilledButton, 'ログイン'),
      );
    }

    testWidgets('パスワードが違うと、違うと伝える', (tester) async {
      await openReauthentication(
        tester,
        userFailingReauthentication('invalid-credential'),
      );

      final errors = await passwordLogin(tester);

      expect(find.text('パスワードが正しくありません。'), findsOneWidget);
      expect(errors, isEmpty);
    });

    testWidgets('パスワードでの想定していない失敗では、ログインできなかったと伝え、エラーとして集める', (tester) async {
      await openReauthentication(
        tester,
        userFailingReauthentication('network-request-failed'),
      );

      final errors = await passwordLogin(tester);

      expect(find.text('ログインできませんでした。'), findsOneWidget);
      expect(errors, [isA<FirebaseAuthException>()]);
    });

    testWidgets('Google で別のアカウントを選ぶと、今のアカウントを選ぶよう伝える', (tester) async {
      await openReauthentication(tester, _PopupFailingUser('user-mismatch'));

      final errors = await tapCollectingErrors(tester, find.text('Google で続行'));

      expect(find.text('現在ログインしている Google アカウントを選択してください。'), findsOneWidget);
      expect(errors, isEmpty);
    });

    testWidgets('Google での想定していない失敗では、ログインできなかったと伝え、エラーとして集める', (tester) async {
      await openReauthentication(
        tester,
        _PopupFailingUser('network-request-failed'),
      );

      final errors = await tapCollectingErrors(tester, find.text('Google で続行'));

      expect(find.text('ログインできませんでした。'), findsOneWidget);
      expect(errors, [isA<FirebaseAuthException>()]);
    });

    testWidgets('ログインできたあとにもう一度ログインを求めるときは、前の失敗を出さない', (tester) async {
      var attempts = 0;
      final user = googleUser();
      // 一度目だけ間違える
      whenCalling(
        Invocation.method(#reauthenticateWithCredential, [
          predicate((_) => ++attempts == 1),
        ]),
      ).on(user).thenThrow(FirebaseAuthException(code: 'invalid-credential'));
      // ログインしたあとも、パスワードの設定はもう一度ログインを求める
      await openReauthentication(tester, user);
      await passwordLogin(tester);
      expect(find.text('パスワードが正しくありません。'), findsOneWidget);

      await passwordLogin(tester);

      expect(find.text('本人確認'), findsOneWidget);
      expect(find.text('パスワードが正しくありません。'), findsNothing);
    });

    testWidgets('Google のポップアップを閉じたときは、何も伝えない', (tester) async {
      await openReauthentication(
        tester,
        _PopupFailingUser('popup-closed-by-user'),
      );

      final errors = await tapCollectingErrors(tester, find.text('Google で続行'));

      expect(find.text('ログインできませんでした。'), findsNothing);
      expect(errors, isEmpty);
    });

    testWidgets('Google では、連携しているアカウントを選んだ状態でポップアップを開く', (tester) async {
      final user = _PopupRecordingUser();
      await openReauthentication(tester, user);

      await tester.tap(find.text('Google で続行'));
      await tester.pumpAndSettle();

      expect(user.providers.single.parameters, {
        'login_hint': 'taro.google@example.com',
      });
    });

    testWidgets('今のアカウントで入るので、メールアドレスを聞かない', (tester) async {
      await openReauthentication(tester, googleUser());

      expect(find.widgetWithText(TextField, 'パスワード'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'メールアドレス'), findsNothing);
    });

    testWidgets('何度も間違えたときは、しばらくログインできないと伝える', (tester) async {
      await openReauthentication(
        tester,
        userFailingReauthentication('too-many-requests'),
      );

      final errors = await passwordLogin(tester);

      expect(find.text('試行回数が多すぎます。しばらくしてからもう一度お試しください。'), findsOneWidget);
      expect(errors, isEmpty);
    });

    testWidgets('戻るボタンで、入力したままの変更のダイアログに戻る', (tester) async {
      await openReauthentication(tester, googleUser());

      await tester.tap(find.byTooltip('戻る'));
      await tester.pumpAndSettle();

      expect(find.text('本人確認'), findsNothing);
      expect(find.text('パスワードを設定する'), findsWidgets);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'a-strong-password',
      );
    });
  });

  testWidgets('メールアドレスの変更でもう一度ログインしたら、入力したアドレスに確認メールを送ったと伝える', (tester) async {
    final user = googleUser();
    var sent = <String>[];
    var attempts = 0;
    // 一度目は再認証を求める
    whenCalling(
      Invocation.method(#verifyBeforeUpdateEmail, [
        predicate<String>((email) {
          sent.add(email);
          return ++attempts == 1;
        }),
        anything,
      ]),
    ).on(user).thenThrow(FirebaseAuthException(code: 'requires-recent-login'));
    // 今のアカウントのアドレスでなければ、ログインできない
    whenCalling(
      Invocation.method(#reauthenticateWithCredential, [
        predicate<AuthCredential>(
          (c) => (c as EmailAuthCredential).email != 'taro@example.com',
        ),
      ]),
    ).on(user).thenThrow(FirebaseAuthException(code: 'invalid-credential'));
    await pumpSettings(tester, user);
    await tester.tap(find.text('変更する'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'new@example.com');
    await tester.pump();
    await tester.tap(find.text('送信'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, 'パスワード'), 'password');

    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'ログイン'));
    await tester.pumpAndSettle();

    expect(sent, ['new@example.com', 'new@example.com']);
    expect(find.text('本人確認'), findsNothing);
    expect(find.text('確認メールを送信しました'), findsOneWidget);
  });

  testWidgets('画面の題はアプリバーに任せ、小見出しはコンソールと同じ大きさにする', (tester) async {
    await pumpSettings(tester, googleUser(), width: 1000);
    final textTheme = Theme.of(tester.element(find.text('アカウント'))).textTheme;

    expect(find.text('設定'), findsNothing);
    expect(tester.widget<Text>(find.text('アカウント')).style, textTheme.titleLarge);
  });

  testWidgets('スマホの幅でも全画面にせず、キャンセルで閉じる', (tester) async {
    await pumpSettings(tester, googleUser(), width: 360);

    await tester.tap(find.text('変更する'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.byTooltip('閉じる'), findsNothing);

    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();

    expect(find.text('メールアドレスを変更する'), findsNothing);
  });

  testWidgets('スマホの幅でもう一度ログインを求めるとき、フォームを画面の中央に置く', (tester) async {
    await pumpSettings(
      tester,
      userFailingPasswordUpdate('requires-recent-login'),
      width: 599,
    );
    await tester.tap(find.text('設定する'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'a-strong-password');
    await tester.pump();
    await tester.tap(find.widgetWithText(TextButton, '設定'));
    await tester.pumpAndSettle();

    final button = tester.getRect(find.widgetWithText(FilledButton, 'ログイン'));
    expect(button.center.dx, moreOrLessEquals(599 / 2));
  });

  testWidgets('入力しているときに幅が変わっても、入力が消えない', (tester) async {
    await pumpSettings(tester, googleUser(), width: 599);
    await tester.tap(find.text('変更する'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'typing@example.com');
    await tester.pump();

    tester.view.physicalSize = const Size(1280, 1600);
    await tester.pumpAndSettle();

    expect(find.text('typing@example.com'), findsOneWidget);
  });

  testWidgets('ダイアログの外を押すと閉じる', (tester) async {
    await pumpSettings(tester, googleUser());
    await tester.tap(find.text('変更する'));
    await tester.pumpAndSettle();

    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();

    expect(find.text('メールアドレスを変更する'), findsNothing);
  });
}
