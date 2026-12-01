# 既定のロールでは広すぎるところに使う。tfConfigReader は bootstrap が持つ。
locals {
  custom_roles = merge({
    authConfigDeployer = {
      title       = "Auth config deployer"
      description = "blocking functions の登録に必要な Auth 設定の読み書きのみ。ユーザー情報には触れない。"
      stage       = "GA"
      permissions = ["firebaseauth.configs.get", "firebaseauth.configs.update"]
    }
    runIamSetter = {
      title       = "Run IAM setter"
      description = "Cloud Run サービスの invoker 設定に必要。firebase deploy が関数の呼び出し許可を設定する。"
      stage       = "GA"
      permissions = ["run.services.setIamPolicy"]
    }
    secretConfigManager = {
      title       = "Secret config manager"
      description = "Secret の入れ物と、誰が読めるかを管理する。値を読む権限と、消す権限は含めない。"
      stage       = "GA"
      permissions = [
        "secretmanager.secrets.create",
        "secretmanager.secrets.get",
        "secretmanager.secrets.getIamPolicy",
        "secretmanager.secrets.list",
        "secretmanager.secrets.setIamPolicy",
        "secretmanager.secrets.update",
      ]
    }
    # roles/storage.admin はオブジェクトの読み書きまで含むので、バケットの設定だけを切り出した。
    # 消す権限は含めない。
    bucketConfigManager = {
      title       = "Bucket config manager"
      description = "バケットの作成と設定、誰が読み書きできるかを管理する。オブジェクトを読み書きする権限と、消す権限は含めない。"
      stage       = "GA"
      permissions = [
        "storage.buckets.create",
        "storage.buckets.get",
        "storage.buckets.getIamPolicy",
        "storage.buckets.list",
        "storage.buckets.setIamPolicy",
        "storage.buckets.update",
      ]
    }
    # roles/run.admin はサービスの設定と IAM まで変えられる。Job の作成と設定だけを切り出した。
    # Job のイメージは backend と揃えるので、backend のサービスを読む。消す権限は含めない。
    # Job を作る・変えるときは、作る側がそのイメージを Artifact Registry から読めないと 403 になる。
    runJobConfigManager = {
      title       = "Run job config manager"
      description = "定期ジョブの Cloud Run Job の作成と設定、誰が起動できるかを管理する。サービスとイメージは読むだけで、消す権限は含めない。"
      stage       = "GA"
      permissions = [
        "artifactregistry.repositories.downloadArtifacts",
        "run.jobs.create",
        "run.jobs.get",
        "run.jobs.getIamPolicy",
        "run.jobs.setIamPolicy",
        "run.jobs.update",
        "run.operations.get",
        "run.services.get",
      ]
    }
    # Workflow が Job の終わりを待つのに要る。Job の起動は Job ごとに roles/run.invoker で付ける。
    runJobWatcher = {
      title       = "Run job watcher"
      description = "Cloud Run Job の実行の終わりを待つための、操作と実行の読み取りのみ。"
      stage       = "GA"
      permissions = ["run.executions.get", "run.operations.get"]
    }
    # roles/workflows.editor は実行まで作れる。消す権限は含めない。
    workflowConfigManager = {
      title       = "Workflow config manager"
      description = "定期ジョブの Workflow の作成と設定のみ。実行と、消す権限は含めない。"
      stage       = "GA"
      permissions = [
        "workflows.operations.get",
        "workflows.workflows.create",
        "workflows.workflows.get",
        "workflows.workflows.update",
      ]
    }
    # roles/monitoring.uptimeCheckConfigEditor は消す権限を含む。消す権限は含めない。
    uptimeCheckConfigManager = {
      title       = "Uptime check config manager"
      description = "稼働時間チェックの作成と設定のみ。消す権限は含めない。"
      stage       = "GA"
      permissions = [
        "monitoring.uptimeCheckConfigs.create",
        "monitoring.uptimeCheckConfigs.get",
        "monitoring.uptimeCheckConfigs.list",
        "monitoring.uptimeCheckConfigs.update",
      ]
    }
    # roles/artifactregistry.writer はイメージの push まで含む。タグの付け替えだけを切り出した。
    # Artifact Registry の API (gcloud artifacts docker tags add) で付け替える。docker push や crane は
    # push の権限が要るので使えない。gcloud は付け替えで古いタグを消して作り直すことがあるので、タグを消す権限も含める。
    imageTagMover = {
      title       = "Image tag mover"
      description = "Artifact Registry のイメージにタグを付ける・付け替えるのみ。イメージを push する権限と、イメージを消す権限は含めない。"
      stage       = "GA"
      permissions = [
        "artifactregistry.repositories.get",
        "artifactregistry.tags.create",
        "artifactregistry.tags.delete",
        "artifactregistry.tags.get",
        "artifactregistry.tags.list",
        "artifactregistry.tags.update",
        "artifactregistry.versions.get",
      ]
    }
    # roles/artifactregistry.repoAdmin はイメージを直接消せる。リポジトリの作成と設定だけを切り出した。
    # 設定には消す決まりも含むので、決まりを通してイメージを消すことはできる。
    artifactRegistryRepoManager = {
      title       = "Artifact Registry repository manager"
      description = "Artifact Registry のリポジトリの作成と設定 (消す決まりを含む) のみ。イメージを読み書きする権限と、リポジトリやイメージを直接消す権限は含めない。"
      stage       = "GA"
      permissions = [
        "artifactregistry.repositories.create",
        "artifactregistry.repositories.get",
        "artifactregistry.repositories.update",
      ]
    }
    # roles/artifactregistry.reader はイメージも引けるので、plan にはリポジトリの設定を読むだけを切り出した。
    artifactRegistryRepoViewer = {
      title       = "Artifact Registry repository viewer"
      description = "Artifact Registry のリポジトリの設定を読むのみ。イメージは引けない。"
      stage       = "GA"
      permissions = ["artifactregistry.repositories.get"]
    }
    # roles/firebaseauth.admin は Auth の設定まで変えられる。
    authUserRemover = {
      title       = "Auth user remover"
      description = "教室ディスプレイの匿名アカウントを確かめて消すための、ユーザーの読み取りと削除のみ。設定には触れない。"
      stage       = "GA"
      permissions = ["firebaseauth.users.delete", "firebaseauth.users.get"]
    }
    # roles/firebaseauth.admin は Auth の設定まで変えられる。
    authUserUpdater = {
      title       = "Auth user updater"
      description = "連携する Google アカウントの差し替えのための、ユーザーの更新のみ。設定には触れない。"
      stage       = "GA"
      permissions = ["firebaseauth.users.update"]
    }
    # roles/viewer は Firestore のドキュメントまで読めるので、設定の読み取りだけを切り出した。
    claudeConfigReader = {
      title       = "Claude config reader"
      description = null
      stage       = "ALPHA"
      permissions = ["datastore.databases.get", "datastore.indexes.list", "firebaseauth.configs.get"]
    }
  }, local.seed_custom_roles)
}

resource "google_project_iam_custom_role" "this" {
  for_each = local.custom_roles

  role_id     = each.key
  title       = each.value.title
  description = each.value.description
  stage       = each.value.stage
  permissions = each.value.permissions
}
