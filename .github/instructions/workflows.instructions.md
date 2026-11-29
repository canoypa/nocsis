---
applyTo: ".github/workflows/**"
paths:
  - ".github/workflows/**"
---

# GitHub Actions

破っても CI が通ってしまう前提が2つある。どちらも該当箇所のコメントに理由が書いてあるので、編集・複製の前にそこを読む。

## build ジョブに environment を宣言しない

`reusable-build_*.yml` が `environment` を持つと、その OIDC トークンが `attribute.environment` に束縛された `wlif-deploy` を引けるようになる。つまりビルドジョブがデプロイ権限に届く。両者を分ける境界はここにしかない。

向き先の project はビルドもデプロイも呼び出し元が入力で渡す。ビルドの向き先とデプロイ先が一致しているかは、デプロイ側の `Verify image target` / `Verify build target` が突き合わせる。デプロイ権限をその environment のジョブに限っているのは WIF の束縛で、デプロイ先を間違えて渡しても認証で落ちる。

## デプロイ経路自身が lint / test を待つ

`deploy_prod.yml` の `needs` から lint / test を外さない。ruleset の required status check は admin が bypass できる。「lint / test を通ったものだけが本番に出る」をリポジトリ内で保証できるのは、この `needs` だけ。

`deploy_stg.yml` は速さを優先して、backend と frontend のデプロイは lint / test を待たない。ただし functions のデプロイは待つ。ここで Firestore のルールも出るので、テストを通っていないルールで本物のアカウントがある Staging のデータを開けないようにする。`workflow_dispatch` は PR を経由しないので、それを止められるのはこの `needs` だけ。
