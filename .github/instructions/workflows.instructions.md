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

本番と Staging は同じ `reusable-deploy.yml` を呼ぶ。その中で、ほかのデプロイのジョブは `verify_ci` を祖先に持つ。この `needs` を外さない。ruleset の required status check は admin が bypass でき、`workflow_dispatch` は PR を経由しない。「CI を通ったものだけが出る」をリポジトリ内で保証できるのは、この `needs` だけ。`reusable-verify_ci.yml` は、`ci-ok` の残す tree (`tested-tree` の注記) と出すコミットの tree を突き合わせ、同じ中身を CI が通していればそれを使い、なければその場で lint と test を流す。

Staging だけの並びや例外を足さない。Staging は本番と同じ経路を確かめる場所なので、違いは呼び出し元の入力 (インフラとマイグレーションを develop のときだけ流す、frontend のビルドにキャッシュを使う) と、PR の確認中に develop を出さない `gate` に限る。
