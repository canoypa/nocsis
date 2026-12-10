# infra

Staging (`nocsis-development`) と本番 (`class-clock-40088`) の GCP / Firebase の設定と、GitHub の environment を Terraform で管理する。

| ディレクトリ | 中身 |
| --- | --- |
| `modules/nocsis/` | 両環境に共通の定義 |
| `staging/` / `production/` | 環境ごとの値と state の置き場 |
| `github/` | GitHub の environment、その変数と secret の名前。state は本番のプロジェクトの `class-clock-40088-github-tfstate` バケット |
| `bootstrap/` | Terraform が自分では作れないもの (state バケットと Terraform 自身の SA) を作るスクリプト |

## 反映の流れ

- PR を出すと、`infra.yml` が両環境の `plan` を流す。結果は Actions の Summary に、変えるリソースの一覧だけが出る。
- `apply` はデプロイのワークフローが、アプリを出す前に流す。`develop` から Deploy to Staging を流すと Staging に、`main` にマージすると本番に `apply` される (ほかのブランチから Staging に出したときは `apply` しない)。Production environment に承認者は置かず、デプロイできるブランチを `main` に絞っている。
- `github/` は `develop` へのマージで、GitHub environment から `apply` される。本番のリリースは待たない。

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

GitHub の設定を読むトークンと書くトークンは、リポジトリの owner が一度だけ置く。secret は Terraform では持たない (自分を動かすトークンを消せないように)。

- plan: fine-grained PAT。Repository access は nocsis だけ、Expiration は No expiration。
- apply: リポジトリを操作する GitHub App (bot) のトークンを、ジョブごとに作る。bot の鍵からは書き込める権限のトークンも作れるので、PR の CI から読めるリポジトリの secret には置かない。

| 置くもの | 置き場所 | 権限 (Repository permissions) |
| --- | --- | --- |
| `TF_GITHUB_PLAN_TOKEN` | リポジトリの secret | Actions / Environments / Secrets を Read-only |
| `BOT_CLIENT_ID` (変数) と `BOT_PRIVATE_KEY` | GitHub environment | bot に Actions / Contents / Secrets を Read-only、Administration / Environments / Pull requests を Read and write。apply はこのうち Actions / Secrets の Read と Administration / Environments の Write に絞る |

## 手元で plan を見る

state バケットを読める権限があれば、手元でも見られる。

```sh
cd infra/staging
terraform init
terraform plan -lock=false
```

## apply が作りかけのリソースで止まったとき

作るのが途中で失敗したリソースは、state に tainted で残り、次の apply はそれを消して作り直そうとする。tf-apply に消す権限を持たせていないリソース (Cloud Run の Job、Secret、稼働時間チェックなど) は、そこで止まり続ける。Cloud Run の Job は `deletion_protection` でも止まる。

実物ができていて使えるなら、作り直さずに untaint する。CI には untaint する手段がないので、state を書ける owner が手元で流す。止まった Infra のジョブの環境 (`staging` / `production` / `github`) のディレクトリで流す。アドレスは、シェルに角かっこと引用符を崩されないように単一引用符で囲む。

```sh
cd infra/<環境>
terraform init
terraform untaint '<リソースのアドレス>'
# 例: terraform untaint 'module.nocsis.google_cloud_run_v2_job.scheduled["dayduty-notify"]'
```

実物が使えないなら、コンソールで消してから `terraform state rm '<リソースのアドレス>'` し、次の apply で作らせる。

どちらも、そのあと止まった Infra の run を再実行する。
