import 'dart:async';

import 'package:chopper/chopper.dart' as chopper;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:nocsis/core/unexpected_failure.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:mock_exceptions/mock_exceptions.dart';
import 'package:mocktail/mocktail.dart' show any, when;
import 'package:nocsis/features/settings/google_account_token_provider.dart';
import 'package:nocsis/features/settings/email/page.dart';
import 'package:nocsis/features/settings/page.dart';
import 'package:nocsis/features/settings/password/page.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/firebase.dart';
import 'package:nocsis/features/reauthentication/page.dart';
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

  /// 発行した時刻 (サーバーの時計)。ログインした直後のトークンなら authTime と同じ
  @override
  final DateTime issuedAtTime;

  @override
  String get signInProvider => 'google.com';

  @override
  Map<String, dynamic>? get claims => null;

  _IdToken(this.authTime, {DateTime? issuedAtTime})
    : issuedAtTime = issuedAtTime ?? authTime;
}

/// 再認証を求める時間よりずっと前
final _longAgo = DateTime(2020);

MockUser googleUser({
  List<UserInfo> extra = const [],
  Duration sinceLogin = Duration.zero,
}) => MockUser(
  email: 'taro@example.com',
  providerData: [
    _Provider('google.com', email: 'taro.google@example.com'),
    ...extra,
  ],
  idTokenResult: _IdToken(_longAgo, issuedAtTime: _longAgo.add(sinceLogin)),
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
        idTokenResult: _IdToken(_longAgo),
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
        idTokenResult: _IdToken(_longAgo),
      );

  @override
  Future<UserCredential> reauthenticateWithPopup(AuthProvider provider) {
    providers.add(provider as GoogleAuthProvider);
    return Future.error(FirebaseAuthException(code: 'popup-closed-by-user'));
  }
}

/// トークンを取り直す通信が、[token] を完了するまで終わらない
// ignore: must_be_immutable
class _SlowTokenUser extends MockUser {
  final token = Completer<IdTokenResult>();

  _SlowTokenUser()
    : super(
        email: 'taro@example.com',
        providerData: [
          _Provider('google.com', email: 'taro.google@example.com'),
        ],
        idTokenResult: _IdToken(_longAgo),
      );

  @override
  Future<IdTokenResult> getIdTokenResult([bool forceRefresh = false]) =>
      forceRefresh ? token.future : super.getIdTokenResult();
}

/// 押したときに、開発者に送られた想定していない失敗を返す
Future<List<Object>> tapCollectingErrors(
  WidgetTester tester,
  Finder finder,
) async {
  final errors = <Object>[];
  final send = sendUnexpectedFailure;
  sendUnexpectedFailure = (error, _) => errors.add(error);
  try {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  } finally {
    sendUnexpectedFailure = send;
  }
  return errors;
}

/// 設定の画面と項目の画面、本人確認のルートだけを持つルーター
GoRouter settingsRouter({String initialLocation = '/groups/g1/settings'}) {
  GoRoute reauthentication() => GoRoute(
    path: 'reauthenticate',
    parentNavigatorKey: rootNavigatorKey,
    builder: (context, state) => const ReauthenticationPage(),
  );
  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: initialLocation,
    routes: [
      GoRoute(
        path: '/groups/:groupId/settings',
        builder: (context, state) => const Scaffold(body: SettingsTopPage()),
        routes: [
          reauthentication(),
          GoRoute(
            path: 'password',
            builder: (context, state) => const SettingsPasswordPage(),
            routes: [reauthentication()],
          ),
          GoRoute(
            path: 'email',
            builder: (context, state) => const SettingsEmailPage(),
            routes: [reauthentication()],
          ),
        ],
      ),
    ],
  );
}

void main() {
  Future<void> pumpSettings(
    WidgetTester tester,
    MockUser user, {
    double width = 1280,
    String initialLocation = '/groups/g1/settings',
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
        child: MaterialApp.router(
          routerConfig: settingsRouter(initialLocation: initialLocation),
        ),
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
    expect(find.text('メールアドレスの変更'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'new@example.com');

    await tester.pump();
    await tester.tap(find.text('送信'));
    await tester.pumpAndSettle();

    expect(find.text('new@example.com に確認メールを送信しました。'), findsOneWidget);
    expect(find.text('メールアドレスの変更'), findsNothing);
  });

  testWidgets('ログインから時間がたっていると、変更の画面より先にもう一度ログインを求める', (tester) async {
    await pumpSettings(
      tester,
      googleUser(sinceLogin: const Duration(minutes: 10)),
    );

    await tester.tap(find.text('変更する'));
    await tester.pumpAndSettle();

    expect(find.text('本人確認'), findsOneWidget);
    expect(find.text('メールアドレスの変更'), findsNothing);
  });

  testWidgets('先に求めた本人確認でログインできたら、変更の画面を開く', (tester) async {
    await pumpSettings(
      tester,
      googleUser(sinceLogin: const Duration(minutes: 10)),
    );
    await tester.tap(find.text('変更する'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, 'パスワード'), 'password');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'ログイン'));
    await tester.pumpAndSettle();

    expect(find.text('本人確認'), findsNothing);
    expect(find.text('メールアドレスの変更'), findsOneWidget);
  });

  testWidgets('先に求めた本人確認から、ログインせずに戻ると、変更の画面を開かない', (tester) async {
    await pumpSettings(
      tester,
      googleUser(sinceLogin: const Duration(minutes: 10)),
    );
    await tester.tap(find.text('変更する'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('戻る'));
    await tester.pumpAndSettle();

    expect(find.text('本人確認'), findsNothing);
    expect(find.text('メールアドレスの変更'), findsNothing);
    expect(find.text('アカウント'), findsOneWidget);
  });

  testWidgets('確かめている間に押し直しても、変更の画面は1枚だけ開く', (tester) async {
    final user = _SlowTokenUser();
    await pumpSettings(tester, user);

    await tester.tap(find.text('変更する'));
    await tester.pump();
    await tester.tap(find.text('変更する'));
    await tester.pump();
    user.token.complete(_IdToken(_longAgo));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('戻る'));
    await tester.pumpAndSettle();

    expect(find.text('メールアドレスの変更'), findsNothing);
    expect(find.text('アカウント'), findsOneWidget);
  });

  testWidgets('直接開いた変更の画面で変更できたら、設定の画面に移る', (tester) async {
    await pumpSettings(
      tester,
      googleUser(),
      initialLocation: '/groups/g1/settings/email',
    );

    await tester.enterText(find.byType(TextField), 'new@example.com');
    await tester.pump();
    await tester.tap(find.text('送信'));
    await tester.pumpAndSettle();

    expect(find.text('メールアドレスの変更'), findsNothing);
    expect(find.text('アカウント'), findsOneWidget);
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
        .widget<FilledButton>(find.widgetWithText(FilledButton, '送信'))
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

      expect(find.text('hanako@example.com に確認メールを送信しました。'), findsOneWidget);
      expect(errors, isEmpty);
    });

    testWidgets('想定していない失敗では、見出しの直下に知らせ、エラーとして集める', (tester) async {
      await submit(
        tester,
        userFailingEmailUpdate('internal-error'),
        'hanako@example.com',
      );

      final errors = await tapCollectingErrors(tester, find.text('送信'));

      expect(find.text(unexpectedProblemMessage), findsOneWidget);
      expect(errors, [isA<FirebaseAuthException>()]);
    });

    testWidgets('通信の失敗では、見出しの直下に知らせるが、エラーとしては集めない', (tester) async {
      await submit(
        tester,
        userFailingEmailUpdate('network-request-failed'),
        'hanako@example.com',
      );

      final errors = await tapCollectingErrors(tester, find.text('送信'));

      expect(find.text(unexpectedProblemMessage), findsOneWidget);
      expect(errors, isEmpty);
    });
  });

  group('パスワードを設定する', () {
    Future<void> openPage(WidgetTester tester, MockUser user) async {
      await pumpSettings(tester, user);
      await tester.tap(find.text('設定する'));
      await tester.pumpAndSettle();
    }

    Finder submit() => find.widgetWithText(FilledButton, '設定');

    testWidgets('6 文字に満たないうちは、設定を押せない', (tester) async {
      await openPage(tester, googleUser());
      await tester.enterText(find.byType(TextField), '12345');
      await tester.pump();

      expect(tester.widget<FilledButton>(submit()).enabled, isFalse);
    });

    testWidgets('6 文字入れると、設定を押せる', (tester) async {
      await openPage(tester, googleUser());
      await tester.enterText(find.byType(TextField), '123456');
      await tester.pump();

      expect(tester.widget<FilledButton>(submit()).enabled, isTrue);
    });

    testWidgets('弱いパスワードは、弱すぎると伝える', (tester) async {
      await openPage(tester, userFailingPasswordUpdate('weak-password'));

      await tester.enterText(find.byType(TextField), '123456');

      await tester.pump();
      await tester.tap(submit());
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextField, 'パスワードが弱すぎます。'), findsOneWidget);
    });

    testWidgets('入っている間にログインから時間がたって弾かれたら、この画面の上でもう一度ログインを求める', (tester) async {
      await openPage(
        tester,
        userFailingPasswordUpdate('requires-recent-login'),
      );

      await tester.enterText(find.byType(TextField), 'a-strong-password');

      await tester.pump();
      await tester.tap(submit());
      await tester.pumpAndSettle();

      expect(find.text('本人確認'), findsOneWidget);
    });

    testWidgets('想定していない失敗では、見出しの直下に知らせ、エラーとして集める', (tester) async {
      await openPage(tester, userFailingPasswordUpdate('internal-error'));

      await tester.enterText(find.byType(TextField), 'a-strong-password');

      await tester.pump();
      final errors = await tapCollectingErrors(tester, submit());

      expect(find.text(unexpectedProblemMessage), findsOneWidget);
      expect(errors, [isA<FirebaseAuthException>()]);
    });

    testWidgets('入力したパスワードを設定できたら、設定したと伝えて設定の画面に戻る', (tester) async {
      final user = googleUser();
      whenCalling(
        Invocation.method(#updatePassword, [isNot('a-strong-password')]),
      ).on(user).thenThrow(FirebaseAuthException(code: 'internal-error'));
      await openPage(tester, user);

      await tester.enterText(find.byType(TextField), 'a-strong-password');

      await tester.pump();
      await tester.tap(submit());
      await tester.pumpAndSettle();

      expect(find.text('パスワードを設定しました。'), findsOneWidget);
      // 戻った画面には変わったところが見えないので、閉じるまで出しておく
      await tester.pump(const Duration(seconds: 10));
      expect(find.text('パスワードを設定しました。'), findsOneWidget);
      expect(find.text('パスワードの設定'), findsNothing);
      expect(find.text('アカウント'), findsOneWidget);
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

  testWidgets('別アカウントと連携するときにもう一度ログインせずに戻ると、アカウントを選ぶダイアログを開かない', (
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
    expect(find.text('本人確認'), findsOneWidget);
    await tester.tap(find.byTooltip('戻る'));
    await tester.pumpAndSettle();

    expect(find.text('本人確認'), findsNothing);
    expect(find.text('アカウントを選択'), findsNothing);
    expect(picked, 0);
  });

  testWidgets('別アカウントとの連携に想定せず失敗すると、見出しの直下に問題が発生したと出し、エラーとして集める', (
    tester,
  ) async {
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

    expect(find.text('問題が発生しました。'), findsOneWidget);
    expect(errors, hasLength(1));
  });

  testWidgets('選んだ Google アカウントが別のユーザーと連携済みなら、見出しの直下にそう出し、選び直して変更できたら消す', (
    tester,
  ) async {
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
    const linked =
        '選択した Google アカウントは、すでに別のユーザーと連携されています。別の Google アカウントを選択してください。';
    await tester.tap(find.text('別アカウントと連携する'));
    await tester.pumpAndSettle();
    expect(find.text(linked), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);

    await tester.tap(find.text('別アカウントと連携する'));
    await tester.pumpAndSettle();

    expect(find.text(linked), findsNothing);
    expect(find.text('Google の連携を変更しました。'), findsOneWidget);
  });

  testWidgets('連携の変更の途中でほかの画面へ移って失敗したら、戻ったときに見出しの直下に出す', (tester) async {
    final user = MockUser(
      email: 'taro@example.com',
      providerData: [_Provider('google.com', email: 'taro.google@example.com')],
      idTokenResult: _IdToken(DateTime.now()),
    );
    final api = MockApi();
    final answer = Completer<chopper.Response<dynamic>>();
    when(() => api.apiV1MeGoogleAccountPut(body: any(named: 'body')))
        .thenAnswer((_) => answer.future);
    await pumpSettings(
      tester,
      user,
      pickGoogleAccountToken: () async => 'access-token',
      overrides: [apiClientProvider.overrideWith((ref) async => api)],
    );
    await tester.tap(find.text('別アカウントと連携する'));
    await tester.pump();
    await tester.tap(find.text('変更する'));
    await tester.pumpAndSettle();
    expect(find.text('別アカウントと連携する'), findsNothing);

    answer.complete(
      chopper.Response(
        http.Response('{"code":"linked-to-another-user"}', 409),
        null,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('戻る'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        '選択した Google アカウントは、すでに別のユーザーと連携されています。別の Google アカウントを選択してください。',
      ),
      findsOneWidget,
    );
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
      await tester.tap(find.widgetWithText(FilledButton, '設定'));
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

    testWidgets('パスワードが違うと、パスワードの入力欄に出す', (tester) async {
      await openReauthentication(
        tester,
        userFailingReauthentication('invalid-credential'),
      );

      final errors = await passwordLogin(tester);

      expect(find.widgetWithText(TextField, 'パスワードが正しくありません。'), findsOneWidget);
      expect(errors, isEmpty);
    });

    testWidgets('パスワードでの想定していない失敗では、見出しの直下に問題が発生したと出し、エラーとして集める', (
      tester,
    ) async {
      await openReauthentication(
        tester,
        userFailingReauthentication('internal-error'),
      );

      final errors = await passwordLogin(tester);

      expect(find.text('問題が発生しました。'), findsOneWidget);
      expect(errors, [isA<FirebaseAuthException>()]);
    });

    testWidgets('Google で別のアカウントを選ぶと、今のアカウントを選ぶよう伝える', (tester) async {
      await openReauthentication(tester, _PopupFailingUser('user-mismatch'));

      final errors = await tapCollectingErrors(tester, find.text('Google で続行'));

      expect(find.text('現在ログインしている Google アカウントを選択してください。'), findsOneWidget);
      expect(errors, isEmpty);
    });

    testWidgets('Google での想定していない失敗では、見出しの直下に問題が発生したと出し、エラーとして集める', (
      tester,
    ) async {
      await openReauthentication(tester, _PopupFailingUser('internal-error'));

      final errors = await tapCollectingErrors(tester, find.text('Google で続行'));

      expect(find.text('問題が発生しました。'), findsOneWidget);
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
      await tester.tap(find.widgetWithText(FilledButton, '設定'));
      await tester.pumpAndSettle();

      expect(find.text('本人確認'), findsOneWidget);
      expect(find.text('パスワードが正しくありません。'), findsNothing);
    });

    testWidgets('やり直すときは、前の失敗を消す', (tester) async {
      final user = _PopupFailingUser('popup-closed-by-user');
      whenCalling(Invocation.method(#reauthenticateWithCredential, [anything]))
          .on(user)
          .thenThrow(FirebaseAuthException(code: 'too-many-requests'));
      await openReauthentication(tester, user);
      await passwordLogin(tester);
      expect(
        find.text('ログインの試行回数が上限に達しました。しばらくしてからもう一度お試しください。'),
        findsOneWidget,
      );

      await tapCollectingErrors(tester, find.text('Google で続行'));

      expect(
        find.text('ログインの試行回数が上限に達しました。しばらくしてからもう一度お試しください。'),
        findsNothing,
      );
    });

    testWidgets('Google のポップアップを閉じたときは、何も伝えない', (tester) async {
      await openReauthentication(
        tester,
        _PopupFailingUser('popup-closed-by-user'),
      );

      final errors = await tapCollectingErrors(tester, find.text('Google で続行'));

      expect(find.text('問題が発生しました。'), findsNothing);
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

    testWidgets('何度も間違えたときは、しばらくログインできないと見出しの直下に出す', (tester) async {
      await openReauthentication(
        tester,
        userFailingReauthentication('too-many-requests'),
      );

      final errors = await passwordLogin(tester);

      // パスワードの誤りではないので、入力欄には出さない
      expect(
        find.text('ログインの試行回数が上限に達しました。しばらくしてからもう一度お試しください。'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(
          TextField,
          'ログインの試行回数が上限に達しました。しばらくしてからもう一度お試しください。',
        ),
        findsNothing,
      );
      expect(errors, isEmpty);
    });

    testWidgets('戻るボタンで、入力したままの変更の画面に戻る', (tester) async {
      await openReauthentication(tester, googleUser());

      await tester.tap(find.byTooltip('戻る'));
      await tester.pumpAndSettle();

      expect(find.text('本人確認'), findsNothing);
      expect(find.text('パスワードの設定'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'a-strong-password',
      );
    });
  });

  testWidgets('メールアドレスの変更でもう一度ログインしたら、入力したままの画面に戻り、送り直せる', (tester) async {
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
    expect(find.text('本人確認'), findsNothing);
    expect(sent, ['new@example.com']);
    expect(find.text('new@example.com'), findsOneWidget);

    await tester.tap(find.text('送信'));
    await tester.pumpAndSettle();

    expect(sent, ['new@example.com', 'new@example.com']);
    expect(find.text('本人確認'), findsNothing);
    expect(find.text('new@example.com に確認メールを送信しました。'), findsOneWidget);
  });

  testWidgets('画面の題はアプリバーに任せ、小見出しはコンソールと同じ大きさにする', (tester) async {
    await pumpSettings(tester, googleUser(), width: 1000);
    final textTheme = Theme.of(tester.element(find.text('アカウント'))).textTheme;

    expect(find.text('設定'), findsNothing);
    expect(tester.widget<Text>(find.text('アカウント')).style, textTheme.titleLarge);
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
    await tester.tap(find.widgetWithText(FilledButton, '設定'));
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
}
