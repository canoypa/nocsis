resource "google_identity_platform_config" "this" {
  project            = var.project_id
  authorized_domains = var.auth_authorized_domains

  sign_in {
    # メールリンクは開かない。パスワードのない人がメールだけでログインでき、パスワードと認証アプリの組を通らない
    email {
      enabled           = true
      password_required = true
    }
    phone_number {
      enabled = false
    }
    # 教室ディスプレイの端末が使う。使われなくなったアカウントは functions の定期実行が消す
    anonymous {
      enabled = true
    }
  }

  # MANDATORY にしない。Google だけでログインする人や、教室ディスプレイの匿名アカウントにもかかり得る
  mfa {
    state = "ENABLED"
    provider_configs {
      state = "ENABLED"
      totp_provider_config {
        adjacent_intervals = 1
      }
    }
  }

  lifecycle {
    # ブロッキング関数は functions のデプロイ (firebase deploy) が登録する。
    ignore_changes = [blocking_functions]
  }
}

resource "google_identity_platform_default_supported_idp_config" "google" {
  project   = var.project_id
  idp_id    = "google.com"
  enabled   = true
  client_id = var.auth_google_client_id
  # シークレットは Firebase が OAuth クライアントを作ったときに入れたものを使い続ける。
  # Terraform に渡すと Actions の secret が1つ増えるだけで、得るものが無い。
  client_secret = "managed-outside-terraform"

  lifecycle {
    ignore_changes = [client_secret]
  }
}
