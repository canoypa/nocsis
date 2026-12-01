# 1日で消す決まりでも、デプロイが running を付けた版は残す。Job は実行のたびにイメージを引くので、
# 今動いている版を消すと Job が落ちる。
resource "google_artifact_registry_repository" "images" {
  repository_id = "cloud-run-source-deploy"
  location      = var.region
  format        = "DOCKER"
  description   = "Cloud Run Source Deployments"

  cleanup_policy_dry_run = false

  cleanup_policies {
    id     = "delete-after-1-day"
    action = "DELETE"
    condition {
      older_than = "86400s"
    }
  }

  cleanup_policies {
    id     = "keep-running"
    action = "KEEP"
    condition {
      tag_state    = "TAGGED"
      tag_prefixes = ["running"]
    }
  }
}
