# backend と定期ジョブは、鍵を持たずに events-reader になりすましてカレンダーを読む。
# なりすませる相手は binding で全員を書く。手で足した人が残り続けない。
resource "google_service_account_iam_binding" "events_reader_token_creator" {
  service_account_id = google_service_account.this["events-reader"].name
  role               = "roles/iam.serviceAccountTokenCreator"
  members = concat(
    [google_service_account.this["backend-runtime"].member],
    google_service_account.jobs_runtime[*].member,
  )
}

# IAM の変更は、付けてから効くまで少しかかる。apply がここで待つので、後に続く backend のデプロイは効いてから出る。
resource "time_sleep" "events_reader_token_creator" {
  create_duration = "120s"

  triggers = {
    members = join(",", google_service_account_iam_binding.events_reader_token_creator.members)
  }
}
