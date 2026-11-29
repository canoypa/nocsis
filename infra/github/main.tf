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

  # secret も名前だけを持つ。値は画面で入れる。
  environment_secrets = toset([
    "Staging:SEED_ALLOWED_EMAILS",
  ])
  repository_secrets = toset([
    "CREATE_RELEASE_PR_TOKEN",
  ])
}

data "github_user" "canoypa" {
  username = "canoypa"
}

resource "github_repository_environment" "production" {
  repository  = local.repository
  environment = "Production"

  reviewers {
    users = [data.github_user.canoypa.id]
  }
}

resource "github_repository_environment" "staging" {
  repository  = local.repository
  environment = "Staging"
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

# import した secret の値は state に入らない。Terraform からは値を書かない。
# remote_updated_at は Terraform が「効かない」と警告するが、provider のドキュメントが画面で値を
# 変えた secret を作り直さないための書き方として挙げているので残す。
resource "github_actions_environment_secret" "this" {
  for_each = local.environment_secrets

  repository  = local.repository
  environment = local.environments[split(":", each.key)[0]]
  secret_name = split(":", each.key)[1]
  value       = "placeholder"

  lifecycle {
    ignore_changes = [value, value_encrypted, remote_updated_at]
  }
}

resource "github_actions_secret" "this" {
  for_each = local.repository_secrets

  repository  = local.repository
  secret_name = each.key
  value       = "placeholder"

  lifecycle {
    ignore_changes = [value, value_encrypted, remote_updated_at]
  }
}
