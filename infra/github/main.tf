# GitHub の environment、その変数と secret を持つ。
#
# environment は Staging と Production の両方がこのリポジトリにあるので、GCP のプロジェクトごとの
# root には分けず、ここで1つにまとめて持つ。apply は develop の GitHub environment のジョブだけが流す。
# develop へのマージで Production の保護も変えられるので、防ぐのは develop への PR のレビュー。
terraform {
  required_version = ">= 1.10"

  required_providers {
    github = {
      source  = "integrations/github"
      version = "~> 6.13"
    }
  }

  # tf-github が書き、tf-plan が読める専用のバケット。
  backend "gcs" {
    bucket = "class-clock-40088-github-tfstate"
  }
}

# トークンは GITHUB_TOKEN の環境変数で渡す。PR の plan は読むだけの fine-grained PAT、develop の apply は
# bot のトークンを使う。PAT と bot の鍵の secret は Terraform では持たない (自分を動かすトークンを消せないように)。
provider "github" {
  owner = "canoypa"
}

locals {
  repository = "nocsis"

  # 公開してよい値だけをここに書く。
  environment_variables = {
    # GitHub の設定の state は本番のプロジェクトに置く。
    "GitHub:GCP_PROJECT_ID"         = "class-clock-40088"
    "GitHub:GCP_PROJECT_NUMBER"     = "219141289630"
    "GitHub:BOT_CLIENT_ID"          = "Iv23liK4vrdUfmmhRLsy"
    "Production:APP_URL"            = "https://nocsis.app"
    "Production:GCP_PROJECT_ID"     = "class-clock-40088"
    "Production:GCP_PROJECT_NUMBER" = "219141289630"
    "Staging:APP_URL"               = "https://stg.nocsis.app"
    "Staging:GCP_PROJECT_ID"        = "nocsis-development"
    "Staging:GCP_PROJECT_NUMBER"    = "862064818225"
  }

  # secret は名前だけを確かめる。resource にすると、画面で値を変えたときに apply が値を書き戻すので持たない。
  # このリポジトリの Terraform 自身を動かすトークンもここで確かめる。
  environment_secrets = {
    GitHub     = ["BOT_PRIVATE_KEY"]
    Production = ["TF_GITHUB_APPLY_TOKEN"]
    Staging    = ["SEED_ALLOWED_EMAILS", "SEED_CLASSES_CALENDAR_ID", "SEED_EVENTS_CALENDAR_ID"]
  }
  repository_secrets = ["TF_GITHUB_PLAN_TOKEN"]
}

# 書かない項目は provider の既定値に戻るので、既定値と同じものも書く。prevent_self_review は
# 承認者を置かないと GitHub が値を返さないので書かない。
resource "github_repository_environment" "production" {
  repository        = local.repository
  environment       = "Production"
  wait_timer        = 0
  can_admins_bypass = true

  # 書かないと、どのブランチからでもデプロイできるようになる。
  deployment_branch_policy {
    protected_branches     = false
    custom_branch_policies = true
  }
}

# 本番に出せるのは main だけ。ブランチの規則は import に ID が要り、ID は画面にも plan にも出ないので、
# resource にせず、今ある規則を確かめるだけにする。
# environment の resource を参照すると、それが変わる plan では読むのが apply まで延びて確かめられない。
data "github_repository_environment_deployment_policies" "production" {
  repository  = local.repository
  environment = "Production"
}

check "production_deploys_only_from_main" {
  assert {
    condition     = data.github_repository_environment_deployment_policies.production.policies == tolist([{ type = "branch", pattern = "main" }])
    error_message = "Production にデプロイできるブランチが main だけになっていません。"
  }
}

# Deploy to Staging は任意のブランチから流すので、ブランチを絞らない。
resource "github_repository_environment" "staging" {
  repository        = local.repository
  environment       = "Staging"
  wait_timer        = 0
  can_admins_bypass = true
}

# GitHub の設定 (このディレクトリ) を、本番のリリースを待たずに develop へのマージで apply するための environment。
# develop で流せると、develop へのマージで Production の保護も変えられる。防ぐのは develop への PR のレビューで、
# production_deploys_only_from_main は警告しか出さない。
# develop 以外から借りられないよう、admin にも迂回させない。
resource "github_repository_environment" "github" {
  repository        = local.repository
  environment       = "GitHub"
  wait_timer        = 0
  can_admins_bypass = false

  deployment_branch_policy {
    protected_branches     = false
    custom_branch_policies = true
  }
}

resource "github_repository_environment_deployment_policy" "github" {
  repository     = local.repository
  environment    = github_repository_environment.github.environment
  branch_pattern = "develop"
}

locals {
  environments = {
    GitHub     = github_repository_environment.github.environment
    Production = github_repository_environment.production.environment
    Staging    = github_repository_environment.staging.environment
  }
}

# bot のトークンを使う workflow は、この apply より先に変数が要るので、リポジトリの管理者が画面で置いたものを取り込む。
import {
  to = github_actions_environment_variable.this["GitHub:BOT_CLIENT_ID"]
  id = "nocsis:GitHub:BOT_CLIENT_ID"
}

resource "github_actions_environment_variable" "this" {
  for_each = local.environment_variables

  repository    = local.repository
  environment   = local.environments[split(":", each.key)[0]]
  variable_name = split(":", each.key)[1]
  value         = each.value
}

data "github_actions_environment_secrets" "this" {
  for_each = local.environment_secrets

  name        = local.repository
  environment = each.key
}

data "github_actions_secrets" "repository" {
  name = local.repository
}

locals {
  missing_secrets = concat(
    [for name in local.repository_secrets : name if !contains(data.github_actions_secrets.repository.secrets[*].name, name)],
    flatten([for env, names in local.environment_secrets : [
      for name in names : "${env}:${name}" if !contains(data.github_actions_environment_secrets.this[env].secrets[*].name, name)
    ]]),
  )
}

check "secrets_exist" {
  assert {
    condition     = length(local.missing_secrets) == 0
    error_message = "secret が足りません: ${join(", ", local.missing_secrets)}"
  }
}
