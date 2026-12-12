# CALENDAR_ACCOUNT_KEY の Secret は、Terraform では消さずに管理だけをやめる。値は消すと戻せず、
# tf-apply も Secret を消す権限を持たない。実物はコンソールで消す。
# removed は for_each のキーを指せないので、moved で単独のアドレスに移してから外す。
# 同じ名前の Secret を secrets にまた足すときは、このファイルを消す。残すと moved が plan で止まる。
moved {
  from = module.nocsis.google_secret_manager_secret.this["CALENDAR_ACCOUNT_KEY"]
  to   = google_secret_manager_secret.calendar_account_key
}

removed {
  from = google_secret_manager_secret.calendar_account_key

  lifecycle {
    destroy = false
  }
}
