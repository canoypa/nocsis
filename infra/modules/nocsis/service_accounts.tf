locals {
  service_accounts = merge({
    "wlif-build" = {
      display_name = "WLIF: GitHub Actions build"
      description  = "GitHub Actions の build ジョブが Workload Identity Federation で借りる。Artifact Registry への push のみ。"
    }
    "wlif-deploy" = {
      display_name = "WLIF: GitHub Actions deploy"
      description  = "GitHub Actions の deploy ジョブが Workload Identity Federation で借りる。Cloud Run / Hosting / Firestore ルール、ソースマップの読み書き (上書きと削除は除く)。"
    }
    "backend-runtime" = {
      display_name = "backend runtime"
      description  = "Cloud Run の backend が実行時に使う。Firestore とログ、Auth のユーザーの読み取り・更新・削除、ソースマップの読み取り、トークンを暗号化する鍵、events-reader へのなりすましのみ。"
    }
    "events-reader" = {
      display_name = "Events Reader"
      description  = "Google カレンダーから Class Clock のイベントを取得する"
    }
  }, var.extra_service_accounts)
}

resource "google_service_account" "this" {
  for_each = local.service_accounts

  account_id   = each.key
  display_name = each.value.display_name
  description  = each.value.description
}

# deploy が backend をこの SA で動かすために要る。
locals {
  wlif_deploy_acts_as = {
    "backend-runtime" = "projects/${var.project_id}/serviceAccounts/backend-runtime@${var.project_id}.iam.gserviceaccount.com"
  }
}

resource "google_service_account_iam_member" "wlif_deploy_acts_as" {
  for_each = local.wlif_deploy_acts_as

  service_account_id = each.value
  role               = "roles/iam.serviceAccountUser"
  member             = "serviceAccount:${google_service_account.this["wlif-deploy"].email}"
}
