import { fetchSecret } from "./secret_manager_service.js";

/** gRPC の NOT_FOUND。Secret がない */
const NOT_FOUND = 5;

/** Slack のトークンがなく、Slack と連携していないグループ */
export class SlackNotConfiguredError extends Error {}

/** グループの Slack のトークン */
export const slackToken = async (groupId: string) => {
  try {
    // トークンを入れ直したとき、古いトークンを使い続けないよう毎回読む
    return await fetchSecret(`group_${groupId}-slack_token`, { cache: false });
  } catch (err) {
    if ((err as { code?: unknown }).code === NOT_FOUND)
      throw new SlackNotConfiguredError("Slack のトークンがありません");
    throw err;
  }
};
