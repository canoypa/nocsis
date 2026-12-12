// 使い方: GCLOUD_PROJECT=demo-nocsis FIRESTORE_EMULATOR_HOST=127.0.0.1:8888 \
//   tsx --import ./e2e/fake_external_apis.ts e2e/register_slack.ts
// scripts/seed.ts のグループを Slack と連携させ、メンバーの画面に Slack アカウントの欄を出す。
// seed に入れないのは、seed は Staging にも流し、Staging には Slack のトークンを置かないため
import assert from "node:assert";

import { firestore } from "../src/clients/firebase.js";
import { storeIntegrationToken } from "../src/services/token_vault_service.js";

const projectId =
  process.env.GOOGLE_CLOUD_PROJECT || process.env.GCLOUD_PROJECT;
assert(
  process.env.FIRESTORE_EMULATOR_HOST && projectId?.startsWith("demo-"),
  "エミュレータの demo- で始まるプロジェクトにだけ流せる",
);

await storeIntegrationToken("test_group", "slack", {
  token: "xoxb-e2e",
  // e2e/fake_external_apis.ts の auth.test が返すワークスペース
  account: "TE2E0001",
});

// 閉じないと gRPC の接続が残り、プロセスが終わらない
await firestore.terminate();
