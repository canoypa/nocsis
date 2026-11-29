---
applyTo: "backend/**"
paths:
  - "backend/**"
---

# backend（Hono / Cloud Run）

## OpenAPI が frontend との契約

各コントローラは `hono-openapi` の `describeRoute` と zod スキーマ（`src/resources/v1/`）で定義され、そこから `frontend/swagger/api.json` を生成する。frontend の API クライアントは**コミット済みの** api.json から生成されるため、api.json が古いと backend と食い違ったクライアントができる。

スキーマやルートを変えたら `pnpm run generate-openapi` を実行し、`frontend/swagger/api.json` を同じコミットに含める。CI の `lint-backend` が再生成して `git diff --exit-code` で落とす。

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

### 置き方

- `src/migrations/` に1本1ファイルで置き、`migrate` を export する
- ファイル名は「作った日付_何をするか」にする（例: `20261129_noop.ts`）。日付の後ろは英小文字・数字・`_` だけ

### 流れ方

- デプロイが backend を出した後に、まだ流していないものを名前順に流す
- 流し終えたものは `_migrations` に記録され、次からは流れない
- Staging には develop へのマージで、本番には main へのマージで流れる。ほかのブランチを Staging に出しても流れない
- 1本失敗すると、後のものは流れず、デプロイが失敗で終わる。直したら、デプロイの run の失敗したジョブを流し直す
- 書かずに件数だけ見たいときは、Actions の Migrate Firestore を動かす。件数は Cloud Logging に出る

### データの形を変えるとき

3回のリリースに分ける。

1. 古い形と新しい形の両方を読み、新しい形で書くコードを出す
2. 古い形を新しい形に直すマイグレーションだけを出す
3. 新しい形だけを読むコードを出す

コードとマイグレーションを同じリリースに混ぜない。不具合が出たときにどちらが原因か切り分けられず、コードだけを戻すこともできない。そのため、マイグレーションの PR にはマイグレーションとそのテストだけを入れる。

### 書き方

- 何度流しても同じ結果になるように書く
- 読み書きは `updateDocuments` を使う。新しい形になっているものには `undefined` を返す
- `apply` が false（ドライラン）のときは、書かずに数える
- 返すのは件数だけにする。返したものはログと `_migrations` に残る
- テストはエミュレータで書く。古い形のデータは、前のコードが書く形をそのまま置く
- テストでは、古い形が新しい形になること、二度流しても変わらないこと、ドライランが書かないことを確かめる

### 本番で壊れたとき

本番の Firestore の PITR で、流す前の時点のドキュメントを読み、書き戻す。PITR は7日分あり、Terraform の外で有効にしてある。
