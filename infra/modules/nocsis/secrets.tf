# Secret の入れ物と、誰が読めるかだけを持つ。値 (version) は Terraform に置かない。
# グループごとの group_* は Terraform の外で作るので、入れ物は扱わず、読む権限だけを名前で絞って付ける。
locals {
  secret_accessor_members = merge(
    {
      "backend-runtime"   = google_service_account.this["backend-runtime"].member
      "functions-runtime" = google_service_account.this["functions-runtime"].member
    },
    var.scheduled_jobs_enabled ? { "jobs-runtime" = google_service_account.jobs_runtime[0].member } : {},
  )

  # グループの Slack のトークン (group_<id>-slack_token) だけに当たる条件
  group_slack_token_condition = <<-EOT
    resource.name.startsWith("projects/${data.google_project.this.number}/secrets/group_") &&
    resource.name.extract("/secrets/{name}/").endsWith("-slack_token")
  EOT
}

resource "google_secret_manager_secret" "this" {
  for_each = var.secrets

  project   = var.project_id
  secret_id = each.key

  replication {
    auto {}
  }

  # 消すと値も一緒に消え、戻せない。
  lifecycle {
    prevent_destroy = true
  }
}

# 読める人は binding で全員を書く。member 単位にすると、手で足した人が残り続ける。
resource "google_secret_manager_secret_iam_binding" "accessor" {
  for_each = var.secrets

  secret_id = google_secret_manager_secret.this[each.key].id
  role      = "roles/secretmanager.secretAccessor"
  members   = [for a in each.value : local.secret_accessor_members[a]]
}

# グループの Slack のトークン。管理コンソールで生徒に Slack の人を結びつけるとき、
# ワークスペースの人を一覧するのに API が読む。通知の Job の SA と同じ条件で絞る。
resource "google_project_iam_member" "backend_runtime_slack_tokens" {
  project = var.project_id
  role    = "roles/secretmanager.secretAccessor"
  member  = google_service_account.this["backend-runtime"].member

  condition {
    title      = "group-slack-tokens"
    expression = local.group_slack_token_condition
  }
}
