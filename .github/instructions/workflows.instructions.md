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

## デプロイ経路自身がテストを通ったかを確かめる

`deploy_prod.yml` の `needs` から `verify_ci` を外さない。ruleset の required status check は admin が bypass できる。「CI を通ったものだけが本番に出る」をリポジトリ内で保証できるのは、この `needs` だけ。テストは流し直さず、出すコミットと同じ tree を `ci-ok` が通したかを、`ci-ok` が残す tree (`tested-tree` の注記) で確かめる。

`deploy_stg.yml` は速さを優先して、backend と frontend のデプロイは lint / test を待たない。ただし Firestore のルールのデプロイは待つ。テストを通っていないルールで本物のアカウントがある Staging のデータを開けないようにする。`workflow_dispatch` は PR を経由しないので、それを止められるのはこの `needs` だけ。develop へのマージは、PR の CI の後に develop が動いていることが多く、CI が通した tree と一致しないので、Staging ではテストを流す。
