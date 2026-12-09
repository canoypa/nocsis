# backend の定期ジョブ。ジョブごとに Cloud Run Job を置き、1日1回 Workflow が順に動かす。
# Job ごとに成功・失敗と再試行が残り、コンソールから1つずつ手で動かし直せる。
# Cloud Scheduler の無料枠に収めるため、Scheduler は Workflow を起動する1本だけにする。
locals {
  # 各ジョブを毎日 at (日本時間の HH:MM) に動かす。時刻は上から順に並べる。
  # Scheduler は最初のジョブの時刻に Workflow を起動し、Workflow はその回の各ジョブの時刻まで待って順に動かす。
  # name は Job の名前で、backend の scheduled_jobs_service のジョブの名前と合わせる。
  scheduled_jobs = var.scheduled_jobs_enabled ? [
    # 前日までの日直の帳簿を書く。まだ書いていない日だけを書くので、止まった日は次の実行で追いつく
    { name = "dayduty-finalize", at = "00:00" },
    # 30日以上使われていない教室ディスプレイの匿名アカウントを消す。消したものは消し直さないので、再試行しても同じ結果になる
    { name = "anonymous-users-cleanup", at = "03:00" },
    # 今日の日直を Slack で知らせる。その日に送った相手を残すので、再試行しても同じ人に二重には送らない
    { name = "dayduty-notify", at = "07:00" },
    # 今日の行事を Slack で知らせる。その日に送ったことを残すので、再試行しても二重には送らない
    { name = "events-notify", at = "07:00" },
  ] : []
  scheduled_job_names = toset([for job in local.scheduled_jobs : job.name])
}

# Scheduler が Workflow を起動するときと、Workflow が Job を動かすときに使う。
resource "google_service_account" "scheduled_jobs" {
  count = var.scheduled_jobs_enabled ? 1 : 0

  account_id   = "scheduled-jobs"
  display_name = "scheduled jobs"
  description  = "Cloud Scheduler が定期ジョブの Workflow を起動し、Workflow が Cloud Run Job を動かすときに使う。Job の起動と、その終わりを待つための読み取りのみ。"
}

# Job が実行時に使う。backend の API とは分け、ジョブに要る権限だけを持たせる。
resource "google_service_account" "jobs_runtime" {
  count = var.scheduled_jobs_enabled ? 1 : 0

  account_id   = "jobs-runtime"
  display_name = "jobs runtime"
  description  = "backend の定期ジョブの Cloud Run Job が実行時に使う。Firestore とログ、グループごとの Slack トークン、行事を読むカレンダーの鍵、匿名アカウントの削除のみ。"
}

resource "google_project_iam_member" "jobs_runtime" {
  for_each = var.scheduled_jobs_enabled ? toset([
    "projects/${var.project_id}/roles/authUserRemover",
    "roles/datastore.user",
    "roles/logging.logWriter",
  ]) : toset([])

  project = var.project_id
  role    = each.key
  member  = google_service_account.jobs_runtime[0].member

  depends_on = [google_project_iam_custom_role.this]
}

# tf-apply が、Job を jobs-runtime で、Workflow と Scheduler を scheduled-jobs で動かすように設定するのに要る。
resource "google_service_account_iam_member" "scheduled_jobs_tf_apply" {
  for_each = var.scheduled_jobs_enabled ? {
    "jobs-runtime"   = google_service_account.jobs_runtime[0].name
    "scheduled-jobs" = google_service_account.scheduled_jobs[0].name
  } : {}

  service_account_id = each.value
  role               = "roles/iam.serviceAccountUser"
  member             = local.tf_apply_member
}

# デプロイが Job のイメージを更新すると、Job は jobs-runtime で動く新しい版になる。
resource "google_service_account_iam_member" "jobs_runtime_wlif_deploy" {
  count = var.scheduled_jobs_enabled ? 1 : 0

  service_account_id = google_service_account.jobs_runtime[0].name
  role               = "roles/iam.serviceAccountUser"
  member             = google_service_account.this["wlif-deploy"].member
}

resource "google_project_iam_member" "scheduled_jobs" {
  for_each = var.scheduled_jobs_enabled ? toset([
    # Workflows の起動はプロジェクトにしか付けられない。Workflow はこの1つだけ。
    "roles/workflows.invoker",
    # Job の起動は Job ごとに付ける。終わりを待つにはプロジェクトの読み取りが要る。
    "projects/${var.project_id}/roles/runJobWatcher",
    # 失敗した Job を Workflow の sys.log で残す。
    "roles/logging.logWriter",
  ]) : toset([])

  project = var.project_id
  role    = each.key
  member  = "serviceAccount:${google_service_account.scheduled_jobs[0].email}"

  depends_on = [google_project_iam_custom_role.this]
}

# IAM の変更は、付けてから効くまで少しかかる。付けた直後に Job・Workflow・Scheduler を作ると 403 になるので、
# 作る前に待つ。待つのはこれを作るときと、tf-apply のロールの権限が変わったときだけ。
resource "time_sleep" "scheduled_jobs_iam" {
  count = var.scheduled_jobs_enabled ? 1 : 0

  create_duration = "120s"

  # tf-apply のロールの権限を足したときも、効くまで待ってから Job などを作る・変える。
  triggers = {
    tf_apply_permissions = join(",", flatten([
      for name in ["runJobConfigManager", "workflowConfigManager"] : local.custom_roles[name].permissions
    ]))
  }

  depends_on = [
    google_project_iam_member.tf_apply,
    google_service_account_iam_member.scheduled_jobs_tf_apply,
    google_service_account_iam_member.jobs_runtime_wlif_deploy,
    google_project_iam_member.jobs_runtime,
    google_project_iam_member.scheduled_jobs,
  ]
}

# Job は backend と同じイメージで動く。イメージはデプロイが揃えるので、作るときだけ今の backend のものを使う。
# マイグレーションの Job は Staging にも置き、ここで読んだ backend のイメージを使う。
# そのため scheduled_jobs_enabled では絞らない。
data "google_cloud_run_v2_service" "backend" {
  name     = "backend"
  location = var.region

  # tf-apply がサービスを読む権限は、同じ apply で付ける。付ける前の plan で読むと 403 になるので、付いてから読む。
  depends_on = [time_sleep.scheduled_jobs_iam, time_sleep.migrate_iam]
}

resource "google_cloud_run_v2_job" "scheduled" {
  for_each = local.scheduled_job_names

  name     = each.key
  location = var.region

  # デプロイはこのラベルの Job のイメージを更新する。
  labels = { image = "backend" }

  template {
    task_count = 1

    template {
      service_account = google_service_account.jobs_runtime[0].email
      # ジョブは何度動いても同じ結果になるので、失敗したら再試行する。
      max_retries = 3
      timeout     = "600s"

      containers {
        image   = data.google_cloud_run_v2_service.backend.template[0].containers[0].image
        command = ["node", "--enable-source-maps", "dist/jobs.js"]
        args    = [each.key]

        env {
          name  = "GOOGLE_CLOUD_PROJECT"
          value = var.project_id
        }

        resources {
          limits = {
            cpu    = "1"
            memory = "512Mi"
          }
        }
      }
    }
  }

  lifecycle {
    ignore_changes = [
      client,
      client_version,
      template[0].template[0].containers[0].image,
    ]
  }

  depends_on = [time_sleep.scheduled_jobs_iam]
}

resource "google_cloud_run_v2_job_iam_member" "scheduled_jobs_invoker" {
  for_each = local.scheduled_job_names

  name     = google_cloud_run_v2_job.scheduled[each.key].name
  location = var.region
  role     = "roles/run.invoker"
  member   = "serviceAccount:${google_service_account.scheduled_jobs[0].email}"
}

resource "google_workflows_workflow" "scheduled_jobs" {
  count = var.scheduled_jobs_enabled ? 1 : 0

  name            = "scheduled-jobs"
  description     = "backend の定期ジョブの Cloud Run Job を順に動かす"
  region          = var.region
  service_account = google_service_account.scheduled_jobs[0].email
  source_contents = file("${path.module}/scheduled_jobs.workflow.yaml")
  user_env_vars   = { JOBS = jsonencode(local.scheduled_jobs) }

  depends_on = [
    google_project_service.this,
    time_sleep.scheduled_jobs_iam,
  ]
}

resource "google_cloud_scheduler_job" "scheduled_jobs" {
  count = var.scheduled_jobs_enabled ? 1 : 0

  name        = "scheduled-jobs"
  description = "backend の定期ジョブの Workflow を起動する"
  region      = var.region
  schedule    = format("%d %d * * *", tonumber(split(":", local.scheduled_jobs[0].at)[1]), tonumber(split(":", local.scheduled_jobs[0].at)[0]))
  time_zone   = "Asia/Tokyo"

  # 再試行するのは Workflow の実行を作れなかったときだけ。2つ動いても、ジョブは何度動いても同じ結果になる。
  retry_config {
    retry_count = 3
  }

  http_target {
    http_method = "POST"
    uri         = "https://workflowexecutions.googleapis.com/v1/projects/${var.project_id}/locations/${var.region}/workflows/${google_workflows_workflow.scheduled_jobs[0].name}/executions"

    oauth_token {
      service_account_email = google_service_account.scheduled_jobs[0].email
      scope                 = "https://www.googleapis.com/auth/cloud-platform"
    }
  }

  depends_on = [
    google_project_service.this,
    time_sleep.scheduled_jobs_iam,
  ]
}

# 通知に使うグループの Slack のトークン。group_* の Secret は Terraform の外で作るので、
# Secret ごとではなく名前で絞って読ませる。画面から読むのは secrets.tf の backend_runtime_slack_tokens。
resource "google_project_iam_member" "jobs_runtime_slack_tokens" {
  count = var.scheduled_jobs_enabled ? 1 : 0

  project = var.project_id
  role    = "roles/secretmanager.secretAccessor"
  member  = google_service_account.jobs_runtime[0].member

  condition {
    title      = "group-slack-tokens"
    expression = local.group_slack_token_condition
  }
}
