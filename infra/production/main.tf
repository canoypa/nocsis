terraform {
  backend "gcs" {
    bucket = "class-clock-40088-tfstate"
  }
}

provider "google" {
  project = "class-clock-40088"
  region  = "asia-northeast1"
}

provider "google-beta" {
  project = "class-clock-40088"
  region  = "asia-northeast1"
}

module "nocsis" {
  source = "../modules/nocsis"

  project_id = "class-clock-40088"

  # 日直は帳簿がなくても計算で出せ、帳簿と通知が要るのは本番だけなので、Staging には置かない。
  scheduled_jobs_enabled = true

  auth_authorized_domains = ["class-clock-40088.firebaseapp.com", "class-clock-40088.web.app", "nocsis.app"]
  auth_google_client_id   = "219141289630-1duqb26tbk7dte61804hjqg64qmhfsc2.apps.googleusercontent.com"

  hosting_app_id         = "1:219141289630:web:6988629faf082890b1ad8f"
  hosting_custom_domains = ["nocsis.app"]

  uptime_check_host = "nocsis.app"

  # 承認や制限は environment ごとに違う。別の environment のジョブにこの環境へデプロイさせない。
  wlif_deploy_environments = ["Production"]

  secrets = {
    "CALENDAR_ACCOUNT_KEY" = ["backend-runtime", "functions-runtime", "jobs-runtime"]
    # 利用者が登録したトークンを暗号化する鍵
    "TOKEN_ENCRYPTION_KEY" = ["backend-runtime", "jobs-runtime"]
  }

  # events-reader が Google カレンダーを読む。
  # firebasestorage は Staging では無効でも困っていないが、本番では firebase deploy が呼んでいるので止めない。
  extra_services = ["calendar-json.googleapis.com", "firebasestorage.googleapis.com"]

  # 使っていない API。止める順序は services.tf のコメントを読む。
  retiring_services = [
    "fcm.googleapis.com",
    "fcmregistrations.googleapis.com",
    "firebaseinstallations.googleapis.com",
    "firebaseml.googleapis.com",
    "firebaseremoteconfig.googleapis.com",
    "firebaseremoteconfigrealtime.googleapis.com",
    "googlecloudmessaging.googleapis.com",
    "mlkit.googleapis.com",
    "sql-component.googleapis.com",
    "sqladmin.googleapis.com",
    "testing.googleapis.com",
  ]

  # 手で設定していたもの。要るかは別に決める。
  audit_log_configs = {
    "storage.googleapis.com" = ["ADMIN_READ", "DATA_READ", "DATA_WRITE"]
  }

  extra_service_accounts = {
    "events-reader" = {
      display_name = "Events Reader"
      description  = "Google カレンダーから Class Clock のイベントを取得する"
    }
  }
}
