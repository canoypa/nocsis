# Firestore のマイグレーションを流す Cloud Run Job。backend と同じイメージで、起動するものだけを替える。
# デプロイの後に Actions がこの Job を動かして終わりを待つ。定期ジョブと違い、Staging にも置く。

# Job が実行時に使う。マイグレーションは Firestore を読み書きするだけなので、それとログだけにする。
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

# tf-apply が Job を migrate-runtime で動くように設定するのに、デプロイが Job のイメージを
# 更新して migrate-runtime で動く新しい版を作るのに要る。
# Job を動かす権限は、wlif-deploy がプロジェクトの roles/run.developer で持っている。
resource "google_service_account_iam_member" "migrate_runtime_users" {
  for_each = {
    "tf-apply"    = local.tf_apply_member
    "wlif-deploy" = google_service_account.this["wlif-deploy"].member
  }

  service_account_id = google_service_account.migrate_runtime.name
  role               = "roles/iam.serviceAccountUser"
  member             = each.value
}

# IAM の変更は、付けてから効くまで少しかかる。付けた直後に Job を作ると 403 になるので、作る前に待つ。
# 待つのはこれを作るときだけで、以後の apply では待たない。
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

  # デプロイはこのラベルの Job のイメージを更新する。
  labels = { image = "backend" }

  template {
    task_count = 1

    template {
      service_account = google_service_account.migrate_runtime.email
      # 失敗は Actions で止めて人が見る。マイグレーションは流し直せるので、直してからもう一度流す。
      max_retries = 0
      timeout     = "1800s"

      containers {
        image   = data.google_cloud_run_v2_service.backend.template[0].containers[0].image
        command = ["node", "--enable-source-maps", "dist/migrate.js"]
        # 引数を持たせないのは、既定をドライランにするため。書くときは Actions が --apply を渡して動かすので、
        # コンソールからそのまま動かしても書かない。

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
