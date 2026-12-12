// 使い方: tsx --import ./e2e/fake_external_apis.ts e2e/register_slack.ts
// scripts/seed.ts のグループを Slack と連携させ、メンバーの画面に Slack アカウントの欄を出す。
// seed に入れないのは、seed は Staging にも流し、Staging には Slack のトークンを置かないため
import { storeIntegrationToken } from "../src/services/token_vault_service.js";

await storeIntegrationToken("test_group", "slack", {
  token: "xoxb-e2e",
  // e2e/fake_external_apis.ts の auth.test が返すワークスペース
  account: "TE2E0001",
});
