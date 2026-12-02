# GitHub の設定 (infra/github) を apply する置き場。開発のための設定なので、本番のリリースを待たずに
# develop へのマージで流す。そのため本番の tf-apply とは分け、GitHub environment (develop だけ) にだけ
# 束縛した SA が、専用のバケットの state だけを読み書きする。
resource "google_storage_bucket" "github_tfstate" {
  name     = "class-clock-40088-github-tfstate"
  location = "asia-northeast1"

  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"

  # state には GitHub の設定の詳細が入る。消えても戻せるようにする。
  versioning {
    enabled = true
  }

  # apply のたびに版が増えるので、戻すのに使う直近の版だけを残す。
  lifecycle_rule {
    condition {
      with_state         = "ARCHIVED"
      num_newer_versions = 10
    }
    action {
      type = "Delete"
    }
  }

  lifecycle {
    prevent_destroy = true
  }
}

resource "google_service_account" "tf_github" {
  account_id   = "tf-github"
  display_name = "Terraform apply (GitHub settings)"
  description  = "infra/github の apply が GitHub environment から借りる。その state のバケットの読み書きのみ。"
}

resource "google_service_account_iam_binding" "tf_github_wlif" {
  service_account_id = google_service_account.tf_github.name
  role               = "roles/iam.workloadIdentityUser"
  members = [
    "principalSet://iam.googleapis.com/projects/${module.nocsis.project_number}/locations/global/workloadIdentityPools/github-action/attribute.environment/GitHub",
  ]
}

# このバケットの権限は binding で全員を書く。member 単位にすると、手で足した人が残り続ける。
# state のロックを外すのにオブジェクトの削除が要るので、objectAdmin にする。
resource "google_storage_bucket_iam_binding" "github_tfstate_admin" {
  bucket  = google_storage_bucket.github_tfstate.name
  role    = "roles/storage.objectAdmin"
  members = [google_service_account.tf_github.member]
}

# PR の plan は tf-plan が -lock=false で流すので、読めれば足りる。
resource "google_storage_bucket_iam_binding" "github_tfstate_viewer" {
  bucket  = google_storage_bucket.github_tfstate.name
  role    = "roles/storage.objectViewer"
  members = ["serviceAccount:tf-plan@class-clock-40088.iam.gserviceaccount.com"]
}
