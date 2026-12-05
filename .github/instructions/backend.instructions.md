---
applyTo: "backend/**"
paths:
  - "backend/**"
---

# backend（Hono / Cloud Run）

## OpenAPI が frontend との契約

各コントローラは `hono-openapi` の `describeRoute` と zod スキーマ（`src/resources/v1/`）で定義され、そこから `frontend/swagger/api.json` を生成する。frontend の API クライアントは**コミット済みの** api.json から生成されるため、api.json が古いと backend と食い違ったクライアントができる。

スキーマやルートを変えたら `pnpm run generate-openapi` を実行し、`frontend/swagger/api.json` を同じコミットに含める。CI の `lint-backend` が再生成して `git diff --exit-code` で落とす。

書き込みの API の本文やルートを変えたら、frontend の e2e でその操作を通す (frontend.instructions.md の「書き込みの操作を足したら、e2e でも通す」)。backend のテストは手で書いた本文を送るので、生成した API クライアントとのずれは見つからない。

## 認証の後に、認可のミドルウェアを置く

`middlewares/authenticate.ts` は Firebase ID トークンを検証して `currentUserId` を context に置くところで終わる。認可はその後ろに置く `authorize(permission, groupOf("..."))`（`middlewares/authorize.ts`）が `role_bindings` を見て決める。コントローラで参加を確かめ直さない。

権限が1つも無い相手には、リソースがあっても 404 を返す（403 との違いで存在が分かるため）。binding が残ったままグループが消えていることがあるので、グループの存在はコントローラで確かめる。

## テストは `.spec.ts`

対象は `src/**/*.spec.ts`。functions は `.test.ts` なので、綴りを引きずらない。同じ Firestore を共有するため `fileParallelism: false` が要る。

## レスポンスの項目は2段階で外す

frontend の生成クライアントは required の項目をそろっている前提で読む。項目を外したり任意にしたりすると、古い版を開いたままの画面が、データを取り直したときに壊れる。

1. 項目を任意にして `deprecated` を付け、frontend が読まないようにする。backend はまだ返す
2. 1 が本番に出て1日ほど空けてから、backend から項目を外す

リクエストに必須の項目を足すときは逆で、先に任意で受け付ける版を出してから必須にする。古い画面は新しい項目を送らない。

CI の `api-compat` が `api.json` の互換性を壊す変更で落ちる。1 のように意図した変更は、PR に `skip-api-compat` ラベルを付けて再実行すれば通る。ラベルは PR に付いている限り効くので、意図した変更の PR にだけ付ける。

## Firestore のマイグレーション

- `src/migrations/` に `YYYYMMDD_name.ts`（作った日付と、何をするかを英小文字・数字・`_` で）という名前で置き、`migrate` を export する。名前順に流れる。形が違うとビルドとテストが落ちる。
- データの形を変えるときは、リリースを3回に分ける。両方の形を読んで新しい形で書くコード、マイグレーションだけ、新しい形だけを読むコードの順に出す。コードとマイグレーションを同じリリースに入れると、不具合の原因を切り分けられず、コードだけを戻すこともできない。
- 何度流しても同じ結果になるように書く。読み書きには `updateDocuments` を使い、新しい形のドキュメントには `undefined` を返す。
- `apply` が false のときは書かずに数える。返すのは件数だけにする。
- テストはエミュレータで書き、古い形が新しい形になること、二度流しても変わらないこと、ドライランで書かないことを確かめる。
- 本番で壊れたときは、PITR（7日分）で流す前のドキュメントを読んで書き戻す。
