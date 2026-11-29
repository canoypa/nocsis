# 画面で設定していたものを取り込む。apply で取り込まれた後は消してよい。

import {
  to = github_repository_environment.production
  id = "nocsis:Production"
}

import {
  to = github_repository_environment.staging
  id = "nocsis:Staging"
}

import {
  for_each = local.environment_variables
  to       = github_actions_environment_variable.this[each.key]
  id       = "nocsis:${each.key}"
}

# Staging のカレンダー ID は secret に移した。古い変数は state から外すだけにして、GitHub からは
# 画面で消す (Terraform が先に消すと、値をまだ secret に写していなくても消えてしまう)。
removed {
  from = github_actions_environment_variable.external

  lifecycle {
    destroy = false
  }
}
