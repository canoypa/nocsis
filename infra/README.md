# infra

Staging (`nocsis-development`) と本番 (`class-clock-40088`) の GCP / Firebase の設定と、GitHub の environment を Terraform で管理する。

| ディレクトリ | 中身 |
| --- | --- |
| `modules/nocsis/` | 両環境に共通の定義 |
| `staging/` / `production/` | 環境ごとの値と state の置き場 |
| `github/` | GitHub の environment、その変数と secret の名前。state は本番のバケットの `github/` |
| `bootstrap/` | Terraform が自分では作れないもの (state バケットと Terraform 自身の SA) を作るスクリプト |

## 反映の流れ

- PR を出すと、`infra.yml` が両環境の `plan` を流す。結果は Actions の Summary に、変えるリソースの一覧だけが出る。
- `apply` はデプロイのワークフローが、アプリを出す前に流す。`develop` から Deploy to Staging を流すと Staging に、`main` にマージすると本番に `apply` される (ほかのブランチから Staging に出したときは `apply` しない)。Production environment に承認者は置かず、デプロイできるブランチを `main` に絞っている。
- `github/` は本番のリリースでだけ `apply` される。Staging の environment の変更も、本番のリリースで反映される。

公開リポジトリの Actions のログと artifact は誰でも読めるため、plan / apply の本文は出さない。

## 置かないもの

- Secret の値。Terraform は Secret の入れ物と IAM だけを持つ。
- 人のメールアドレスなど、個人を特定できる値。Actions の secret から `sensitive` な変数で渡す。

## 初回だけの準備

プロジェクトの owner が、プロジェクトごとに一度だけ流す。

```sh
./bootstrap/bootstrap.sh nocsis-development Staging
./bootstrap/bootstrap.sh class-clock-40088 Production
```

| 作るもの | 用途 |
| --- | --- |
| `<project>-tfstate` バケット | state。非公開・バージョニング有効 |
| `tf-plan` SA | PR の plan 用。設定と state を読むだけ。リポジトリに束縛 |
| `tf-apply` SA | apply 用。そのプロジェクトの environment にだけ束縛 |

GitHub の設定を読み書きするトークンは、リポジトリの owner が一度だけ作る。どちらも fine-grained PAT で、Repository access は nocsis だけ、Expiration は No expiration。Terraform では持たない (自分を動かすトークンを消せないように)。

| secret | 置き場所 | 権限 (Repository permissions) |
| --- | --- | --- |
| `TF_GITHUB_PLAN_TOKEN` | リポジトリの secret | Actions / Environments / Secrets を Read-only |
| `TF_GITHUB_APPLY_TOKEN` | Production environment の secret | Actions / Secrets を Read-only、Administration / Environments を Read and write |

## 手元で plan を見る

state バケットを読める権限があれば、手元でも見られる。

```sh
cd infra/staging
terraform init
terraform plan -lock=false
```
