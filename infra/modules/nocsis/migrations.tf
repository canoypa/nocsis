# 定期ジョブは本番だけだが、マイグレーションは Staging で先に流して確かめるので、Staging にも置く。

# マイグレーションに必要なのは Firestore とログだけなので、backend とは別の SA にして権限を絞る。
resource "google_service_account" "migrate_runtime" {
  account_id   = "migrate-runtime"
  display_name = "migrate runtime"
  description  = "Firestore のマイグレーションの Cloud Run Job が実行時に使う。Firestore とログのみ。"
}

resource "google_project_iam_member" "migrate_runtime" {
  for_each = toset([
    "roles/datastore.user",
    "roles/logging.logWriter",
  ])

  project = var.project_id
  role    = each.key
  member  = google_service_account.migrate_runtime.member
}

# Job を実行する権限は、wlif-deploy がプロジェクトの roles/run.developer で持っているので、ここでは付けない。
resource "google_service_account_iam_member" "migrate_runtime_users" {
  for_each = {
    "tf-apply"    = local.tf_apply_member
    "wlif-deploy" = google_service_account.this["wlif-deploy"].member
  }

  service_account_id = google_service_account.migrate_runtime.name
  role               = "roles/iam.serviceAccountUser"
  member             = each.value
}

# IAM の変更は反映まで少し時間がかかり、付けた直後に Job を作ると 403 になる。そのため Job を作る前に待つ。
resource "time_sleep" "migrate_iam" {
  create_duration = "120s"

  depends_on = [
    google_project_iam_member.tf_apply,
    google_service_account_iam_member.migrate_runtime_users,
    google_project_iam_member.migrate_runtime,
  ]
}

resource "google_cloud_run_v2_job" "migrate" {
  name     = "nocsis-migrate"
  location = var.region

  # Job は状態を持たず、消えても apply で同じものを作り直せる。守ると、作るのが途中で失敗して
  # tainted になったとき、作り直すために消せず apply が止まる。
  deletion_protection = false

  # デプロイは、このラベルが付いた Job のイメージを backend と同じものに更新する。
  labels = { image = "backend" }

  template {
    task_count = 1

    template {
      service_account = google_service_account.migrate_runtime.email
      # 失敗しても自動では再実行しない。同じ原因でまた失敗するだけなので、原因を直してから流し直す。
      max_retries = 0
      timeout     = "1800s"

      containers {
        image   = data.google_cloud_run_v2_service.backend.template[0].containers[0].image
        command = ["node", "--enable-source-maps", "dist/migrate.js"]
        # コンソールからそのまま実行しても書き込まないように、--apply は付けない。
        # 書くときは Actions が --apply を渡して実行する。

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

  depends_on = [time_sleep.migrate_iam]
}
