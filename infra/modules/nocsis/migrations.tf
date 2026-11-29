# 定期ジョブと違い、本番だけに置かない。Staging で先に流して確かめるから。

# backend の実行用の SA を使い回さない。マイグレーションに要るのは Firestore とログだけだから。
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

# Job を動かす権限はここで付けない。wlif-deploy はプロジェクトの roles/run.developer で持っているから。
resource "google_service_account_iam_member" "migrate_runtime_users" {
  for_each = {
    "tf-apply"    = local.tf_apply_member
    "wlif-deploy" = google_service_account.this["wlif-deploy"].member
  }

  service_account_id = google_service_account.migrate_runtime.name
  role               = "roles/iam.serviceAccountUser"
  member             = each.value
}

# 権限を付けた直後に Job を作らない。IAM の変更は効くまで少しかかり、403 になるから。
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

  # ラベルを外さない。デプロイはこのラベルの Job のイメージを backend に揃えるから。
  labels = { image = "backend" }

  template {
    task_count = 1

    template {
      service_account = google_service_account.migrate_runtime.email
      # 自動で流し直さない。同じ原因でまた失敗するので、人が直してから流すから。
      max_retries = 0
      timeout     = "1800s"

      containers {
        image   = data.google_cloud_run_v2_service.backend.template[0].containers[0].image
        command = ["node", "--enable-source-maps", "dist/migrate.js"]
        # --apply を持たせない。コンソールからそのまま動かしたときに書かないようにするため。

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
