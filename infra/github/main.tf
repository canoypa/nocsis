# GitHub の environment、その変数と secret を持つ。
#
# environment は Staging と Production の両方がこのリポジトリにあるので、GCP のプロジェクトごとの
# root には分けず、ここで1つにまとめて持つ。apply は main の Production のジョブだけが流す。
# develop で流せると、Production の承認を通らずに Production の保護を緩められる。
terraform {
  required_version = ">= 1.10"

  required_providers {
    github = {
      source  = "integrations/github"
      version = "~> 6.13"
    }
  }

  # 本番の tf-apply が書き、tf-plan が読めるバケットに相乗りする。
  backend "gcs" {
    bucket = "class-clock-40088-tfstate"
    prefix = "github"
  }
}

# トークンは GITHUB_TOKEN の環境変数で渡す。PR の plan は読むだけの、main の apply は書ける
# fine-grained PAT を使う。どちらの secret も Terraform では持たない (自分を動かすトークンを消せないように)。
provider "github" {
  owner = "canoypa"
}

locals {
  repository = "nocsis"

  # 公開してよい値だけをここに書く。
  environment_variables = {
    "Production:GCP_PROJECT_ID"     = "class-clock-40088"
    "Production:GCP_PROJECT_NUMBER" = "219141289630"
    "Staging:GCP_PROJECT_ID"        = "nocsis-development"
    "Staging:GCP_PROJECT_NUMBER"    = "862064818225"
  }

  # 値をリポジトリに置かない変数。値は画面で入れ、Terraform は「ある」ことだけを持つ。
  external_environment_variables = toset([
    "Staging:SEED_CLASSES_CALENDAR_ID",
    "Staging:SEED_EVENTS_CALENDAR_ID",
  ])

  # secret は名前だけを確かめる。resource にすると、画面で値を変えたときに apply が値を書き戻すので持たない。
  # このリポジトリの Terraform 自身を動かすトークンもここで確かめる。
  environment_secrets = {
    Production = ["TF_GITHUB_APPLY_TOKEN"]
    Staging    = ["SEED_ALLOWED_EMAILS"]
  }
  repository_secrets = ["CREATE_RELEASE_PR_TOKEN", "TF_GITHUB_PLAN_TOKEN"]
}

data "github_user" "canoypa" {
  username = "canoypa"
}

# 書かない項目は provider の既定値に戻るので、既定値と同じものも書く。
resource "github_repository_environment" "production" {
  repository          = local.repository
  environment         = "Production"
  wait_timer          = 0
  can_admins_bypass   = true
  prevent_self_review = false

  reviewers {
    users = [data.github_user.canoypa.id]
  }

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
  repository          = local.repository
  environment         = "Staging"
  wait_timer          = 0
  can_admins_bypass   = true
  prevent_self_review = false
}

locals {
  environments = {
    Production = github_repository_environment.production.environment
    Staging    = github_repository_environment.staging.environment
  }
}

resource "github_actions_environment_variable" "this" {
  for_each = local.environment_variables

  repository    = local.repository
  environment   = local.environments[split(":", each.key)[0]]
  variable_name = split(":", each.key)[1]
  value         = each.value
}

resource "github_actions_environment_variable" "external" {
  for_each = local.external_environment_variables

  repository    = local.repository
  environment   = local.environments[split(":", each.key)[0]]
  variable_name = split(":", each.key)[1]
  # import した後は使わない。消えて作り直すときだけ、この仮の値で作られる。
  value = "placeholder"

  lifecycle {
    ignore_changes = [value]
  }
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
