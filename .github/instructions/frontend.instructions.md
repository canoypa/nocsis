---
applyTo: "frontend/**"
paths:
  - "frontend/**"
---

# frontend（Flutter Web）

## Firestore に直接アクセスしない

`firestore.rules` はクライアント経路を拒否し、backend が Admin SDK で迂回する前提。必要なデータは Firestore を直接読むのではなく、backend の REST API に生やす（Hosting の `/api/**` が Cloud Run に rewrite される）。

例外は、教室ディスプレイが自分の付与（`role_bindings` の subject が自分）を購読することだけ。登録の解除にすぐ気づくためで、読める範囲はルールで本人の付与に限っている。

## 生成物が git に入っていない

`.g.dart` と `lib/generated/` は ignore されている。`flutter pub get` の後に `flutter pub run build_runner build` を回すまで、analyze もテストも通らない。riverpod のプロバイダ、go_router のルート、json_serializable のモデル、chopper の API クライアントはすべてこれで生える。足したら回し直す。

入力の `swagger/api.json` は backend が生成したものなので、ここを直しても次の生成で戻る。

## Firebase の設定は環境ごとに生成する

`lib/firebase_options_<環境>.dart` は `flutterfire configure --project=<project> --platforms=web --out=lib/firebase_options_<環境>.dart` が生成したもので、手で直さない。どれを使うかは `--dart-define=FIREBASE_ENV=` で選ぶ。指定しなければエミュレータ用の demo-nocsis になる (`flutter run` の debug ビルドはエミュレータに繋ぐ)。`authDomain` の上書きと環境の選択は、手で書いた `lib/firebase_environment.dart` にある。

## ファイルは使う画面で置き場を決める

置き場から、どの画面の変更かが読めるようにする。例は `lib/features/console/displays/`。

- `lib/routes/` には、ルートの定義と、それを組むルーターの仕組み (`DialogPage` など) だけを置く
- 1つの画面だけが使うものは、page でなくても、その画面のフォルダ `lib/features/<画面>/` に置く。画面の単位は URL の画面とそろえる。ダイアログなどの子ルートは、それを開く画面の一部として数える
- 2つ以上の画面が使うものは、部品は `lib/components/`、画面を持たない処理は `lib/core/`、状態は `lib/providers/` に置く。2つ目の画面が使い始めたら、その変更で移す
- 画面のフォルダの中は層で分けずに並べ、役割はファイル名の末尾で示す (`page.dart`、`*_dialog.dart`、`*_provider.dart`)
- `test/` も `lib/` と同じ形にする

## 画面もフォームのダイアログも go で開き、URL を持たせる

go_router の公式の説明どおり、画面は `go` で開く。下に積まれる画面は、ルートの親子 (URL の親子) で決まる。`push` はブラウザの履歴と食い違うので使わない。

- 戻るボタン (←) は URL の親へ戻る。開いた元へは、ブラウザの戻るで戻る
- アプリの中から開いた画面を ← で閉じるときは、`go` に `extra: openedInApp` を渡して開き、`leaveToParent` で閉じる (`lib/core/in_app_navigation.dart`)。pop で閉じると閉じた形が新しい履歴に積まれ、ブラウザの戻るで閉じた画面が開き直す
- 一覧の1件を作る・直すフォームのうち、長さが決まっていて上に何も重ねないものは、URL を持つダイアログにする。ルートの `buildPage` で `DialogPage` (`lib/routes/dialog_page.dart`) を返す。URL の親の画面が下に残り、URL を直接開いても親の上にダイアログが出る。閉じるのは `closeDialog` で、どの閉じ方も画面と同じく URL の親へ戻る。送っている途中に閉じようとしたら (キャンセル・Esc・バリア・ブラウザの戻る)、結果が出るまで待ち、失敗していたら留まる。送信を `pendingOperationsProvider` の `run` で包み、ルートの `onExit` で `settleBeforeExit` を呼ぶ
- 設定の項目と、長さが決まらない入力 (CSV の一括追加など) は画面にする
- URL は Rails の resources にならって動作で名付ける (`new`、`<id>/edit`、`<id>/rename`、`import`)。`<id>` だけの URL は、その1件の詳細の画面ができるまでルートを置かない
- はい/いいえの確認はルートにせず、`showHistoryDialog` で開き、`closeDialog` で閉じる (`lib/core/dialog.dart`)。URL を持たず、ブラウザの戻るではダイアログだけ閉じる
- ダイアログの上に画面やダイアログを積まない。M3 で重ねてよいのは全画面ダイアログの上だけで、URL を持たないダイアログの履歴は下の画面と URL も中身も同じなので、どちらへ戻ったかを見分けられない

## 間は spacing でとる

意味のまとまりごとに `Column` / `Row` を分ければ、間はほぼ `spacing` だけでとれる。同じレベルの要素は同じ間で並ぶので、まとまりどうしの大きめの間は外側の `spacing` で表す。

要素のあいだに `SizedBox` を挟んで個別に調整するのは避ける。挟みたくなったら、まとまりの分け方を見直す。

## 幅の判定は `WindowSizeClass` で、その幅以上かどうかで行う

幅でレイアウトを変えるときは、`lib/core/window_size_class.dart` の `context.windowSizeClass` を読む。一覧と詳細のペインのように、自分に与えられた幅で決めるものは `LayoutBuilder` の幅を `WindowSizeClass.fromWidth` に渡す。

M3 の区分は幅の下限で決まり、あとから区分が足されることがある。区分を名指しせず、その幅以上かどうかで判定する。

- 二択は `context.windowSizeClass >= .expanded` や `< .medium` で書く
- 3 つ以上に分けるときは、`switch` で大きい方から `>= .large => …, >= .medium => …, _ => …` と並べる

## 読み込み中も、データが無くても描けるものは描く

見出し・欄の名前・ボタンのように、データを待たずに描けるものは読み込み中も描き、読み込みの前後で画面の形を変えない。

データから来る中身 (一覧の各行のタイトルや本文、天気など) は、`lib/components/skeleton.dart` の skeleton で場所を示す。欄に入る値は skeleton にせず、欄を描いて値の所を空けておく。例は `lib/features/console/group/page.dart`。

## 画面を足したら、本物のルーターで URL を開くテストも書く

画面のウィジェットを `pumpWidget` するテストとは別に、`routerProvider` でその画面の URL を開き、その URL に留まることを確かめるテストを 1 つ書く (`test/routes/router_test.dart` の `pumpRouter`)。

ウィジェットだけを開くテストは、リダイレクトや親子のルートを通らない。たとえば子ルートにした画面は、その URL を開くと親ルートの画面も下に作られる。親の画面が `initState` で別の URL に移る作りだと、子の画面は開いてすぐ消える。この不具合は、ウィジェットだけのテストでは見つからない。

## 文字数は見たとおりに数える

入力の上限などで文字数を数えるときは、`characters.length` を使う。`String.length` は UTF-16 の単位なので、絵文字などを多く数える。

## 書き込みの操作を足したら、e2e でも通す

利用者が書き込む操作 (保存・追加・削除・並べ替えなど) を足す・変える PR では、その操作を `integration_test` で1回通す。e2e は、Auth と Firestore のエミュレータに繋いだ本物の backend に繋がる (外部 API はモック)。起動の手順は `reusable-test.yml` の e2e ジョブ。

ウィジェットのテストは API クライアントをモックし、backend のテストは手で書いた本文を送る。生成した API クライアントが送る形と、backend が受ける形を突き合わせるのは e2e だけ。両方が緑でも、形がずれていれば本番で 400 になる。

ほかのテストが読む seed のデータ (授業・行事・生徒など) は変えたり消したりしない。手元ではデータが前の実行から残るので、消す・並べ替えるテストは自分で作ったデータに対して行い、もう一度流しても通るようにする。

## 入力欄の値の誤りはその入力欄に、どの入力欄とも結びつかない失敗は見出しの直下に出す

- 出す場所: 失敗が、ある入力欄の値の誤りを指すときは、その入力欄のエラーに出す。手元で確かめたものでも、サーバーが確かめて返したものでも同じ。どの入力欄とも結びつかない操作の失敗は、画面なら `PageBody.showProblem`、ダイアログなら `BasicDialog` の `problem` で、見出しの直下に出す。画面の見出しに説明が付くときは、見出しと説明のまとまりの下に出す。フォーカスが移り、見えなければスクロールする (`lib/components/problem_notice.dart`)
- 出す中身: 利用者が直せて、他人の情報も漏れないときは、何が誤りで、どうすれば直るかを書く。そうでなければ `unexpectedProblemMessage` (「問題が発生しました。」) にする。何の操作かは利用者が分かっているので書かない
- 中身を読み込めなかったときは、見出しの直下の知らせにせず、中身を出すはずの場所に `NoticeText` で `unexpectedProblemMessage` を出す。見出しの直下は利用者の操作の失敗に使う。「再読み込み」のボタンは置かない
- 失敗を SnackBar に出さず、上にダイアログを重ねない。「再試行」も付けない。二重の実行や古い入力の送り直しになる。やり直しは利用者が元のボタンで行い、失敗したら読み直す
- 操作で捕まえた例外は `reportUnexpected` で、扱っていないステータスの返事は `succeededOrReport` か `reportUnexpectedResponse` で開発者に送る (`lib/core/unexpected_failure.dart`)。読み込みの失敗は `ReportProviderFailures` がまとめて送るので、provider では `UnexpectedResponse` を投げる。通信の失敗と 5xx は中で除く
- 結果が出るまでその場所に留まる。画面の操作は `runPageOperation` (入力の誤りで断られることがあれば `runPageOperationOutcome`) で行い、ルートの `onExit` で `settleBeforeExit` を呼ぶ。成功したあとに画面から移るときは、`isLeavingPage` で離れ始めていないかを見る。ダイアログの操作は `runDialogOperation` で行い、結果が出るまで閉じない。閉じようとしても結果を待つ (`lib/core/dialog.dart`)

## 見た目はゴールデンテストで比べる

画面の状態 (中身あり・空・失敗・読み込み中) ごとに、狭い幅と広い幅で画像を撮り、`matchesGoldenFile` で比べる。例は `test/features/licenses/page_golden_test.dart`。

- 字形の描き方が OS で違うので、撮るのも比べるのも Linux だけ。ファイルの先頭に `@TestOn('linux')` を付ける。macOS では回らない
- `setUpAll(loadAppFonts)` (`test/helpers/app_fonts.dart`) で、アプリと同じフォントを読み込む。Noto Sans JP は初回に fonts.gstatic.com から取り、`.dart_tool/app_fonts/` に置く
- 見た目を意図して変える PR では、Linux で `flutter test --update-goldens <ファイル>` を回し、同じ PR で画像を撮り直す。PR の差分に前後の画像が出る
