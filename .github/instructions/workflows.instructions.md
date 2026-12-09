---
applyTo: ".github/workflows/**"
paths:
  - ".github/workflows/**"
---

# GitHub Actions

破っても CI が通ってしまう前提が2つある。どちらも該当箇所のコメントに理由が書いてあるので、編集・複製の前にそこを読む。

## build ジョブに environment を宣言しない

`reusable-build_*.yml` が `environment` を持つと、その OIDC トークンが `attribute.environment` に束縛された `wlif-deploy` を引けるようになる。つまりビルドジョブがデプロイ権限に届く。両者を分ける境界はここにしかない。

その結果、ビルドの向き先は environment の変数から解決できない。呼び出し元が入力で渡し、渡された向き先とデプロイ先が一致しているかはデプロイ側の `Verify image target` / `Verify build target` が突き合わせる。

## デプロイ経路自身が CI を通ったかを確かめる

`deploy_prod.yml` / `deploy_stg.yml` の `needs` から `verify_ci` を外さない。ruleset の required status check は admin が bypass でき、`workflow_dispatch` は PR を経由しない。「CI を通ったものだけが出る」をリポジトリ内で保証できるのは、この `needs` だけ。`reusable-verify_ci.yml` は、`ci-ok` の残す tree (`tested-tree` の注記) と出すコミットを突き合わせ、同じ中身を CI が通していればそれを使い、なければその場で lint と test を流す。

本番は tree 全体を比べる。`deploy_stg.yml` は速さを優先して、backend と frontend のデプロイは `verify_ci` を待たず、Firestore のルールだけが待つ。比べるのもルール (`firestore.rules` と、それを指す `firebase.json`) だけにする。develop へのマージは CI の後に develop が動いていることが多く、tree 全体を比べると毎回テストを流すことになる。
