# backend の定期の仕事。backend は Cloud Run の公開サービスなので、呼び手は backend が
# この SA の OIDC トークンで確かめる。SA 自身はプロジェクトの権限を持たない。
# account_id と audience は backend の AppConfig (JOB_SERVICE_ACCOUNT / JOB_TOKEN_AUDIENCE) と合わせる。
resource "google_service_account" "backend_jobs" {
  count = var.backend_jobs_url == null ? 0 : 1

  account_id   = "backend-jobs"
  display_name = "backend jobs"
  description  = "Cloud Scheduler が backend のジョブを呼ぶときの OIDC トークンにだけ使う。権限は持たない。"
}

# ジョブを作る tf-apply が、この SA をジョブに付けるのに要る。
resource "google_service_account_iam_member" "backend_jobs_tf_apply" {
  count = var.backend_jobs_url == null ? 0 : 1

  service_account_id = google_service_account.backend_jobs[0].name
  role               = "roles/iam.serviceAccountUser"
  member             = local.tf_apply_member
}

# Cloud Scheduler の無料枠に収めるため、呼ぶのは1本だけにし、backend が定期の仕事をまとめて動かす。
# 仕事はどれも呼ぶ回数に依らず同じ結果になるので、頻度は追いつくまでの待ちと Firestore の読み取りの兼ね合いで決める。
resource "google_cloud_scheduler_job" "backend_scheduled" {
  count = var.backend_jobs_url == null ? 0 : 1

  name        = "backend-scheduled"
  description = "backend の定期の仕事を動かす"
  region      = var.region
  schedule    = "5 * * * *"
  time_zone   = "Asia/Tokyo"

  # Hosting の rewrite は Cloud Run への要求を 60 秒で切る。
  attempt_deadline = "60s"

  # 止まった仕事は次の回で追いつくので、呼び直さない。
  retry_config {
    retry_count = 0
  }

  http_target {
    http_method = "POST"
    uri         = "${var.backend_jobs_url}/api/v1/jobs/run"

    oidc_token {
      service_account_email = google_service_account.backend_jobs[0].email
      audience              = "nocsis-backend-jobs"
    }
  }

  depends_on = [
    google_project_service.this,
    google_project_iam_member.tf_apply,
    google_service_account_iam_member.backend_jobs_tf_apply,
  ]
}

# 通知に使うグループの Slack のトークン。group_* の Secret は Terraform の外で作るので、
# Secret ごとではなく名前で絞って読ませる。通知は定期の仕事からだけ送るので、ジョブを置く環境だけに付ける。
resource "google_project_iam_member" "backend_runtime_slack_tokens" {
  count = var.backend_jobs_url == null ? 0 : 1

  project = var.project_id
  role    = "roles/secretmanager.secretAccessor"
  member  = google_service_account.this["backend-runtime"].member

  condition {
    title      = "group-slack-tokens"
    expression = <<-EOT
      resource.name.startsWith("projects/${data.google_project.this.number}/secrets/group_") &&
      resource.name.extract("/secrets/{name}/").endsWith("-slack_token")
    EOT
  }
}
