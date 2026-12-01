# 最小インスタンスにしない。常に1台分の料金がかかる。
# Cloud Run の probe でも代えられない。probe は要求に数えられず、インスタンスを温めない。
resource "google_monitoring_uptime_check_config" "backend" {
  count = var.uptime_check_host == null ? 0 : 1

  display_name = "backend health"
  # 空いたインスタンスは長くて 15 分ほどで落ちる。選べるのは 1・5・10・15 分だけ
  period  = "600s"
  timeout = "10s"

  http_check {
    path         = "/api/health"
    port         = 443
    use_ssl      = true
    validate_ssl = true
  }

  monitored_resource {
    type = "uptime_url"
    labels = {
      project_id = var.project_id
      host       = var.uptime_check_host
    }
  }

  depends_on = [google_project_service.this]
}
