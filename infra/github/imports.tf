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

import {
  for_each = local.external_environment_variables
  to       = github_actions_environment_variable.external[each.key]
  id       = "nocsis:${each.key}"
}

import {
  for_each = local.environment_secrets
  to       = github_actions_environment_secret.this[each.key]
  id       = "nocsis:${each.key}"
}

import {
  for_each = local.repository_secrets
  to       = github_actions_secret.this[each.key]
  id       = "nocsis:${each.key}"
}
