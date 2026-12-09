import { WebClient } from "@slack/web-api";

import { fetchSecret } from "./secret_manager_service.js";
import { readToken } from "./token_vault_service.js";

/** gRPC の NOT_FOUND。Secret がない */
const NOT_FOUND = 5;

/** Slack のトークンがなく、Slack と連携していないグループ */
export class SlackNotConfiguredError extends Error {}

/**
 * グループの Slack のトークン。画面で登録したものを先に見て、無ければ Secret Manager に手で入れたものを読む
 */
export const slackToken = async (groupId: string) => {
  const registered = await readToken(groupId, "slack");
  if (registered) return registered;

  // TODO(#2116): 全グループが画面で登録し直したら、Secret Manager から読むのをやめる

  try {
    // トークンを入れ直したとき、古いトークンを使い続けないよう毎回読む
    return await fetchSecret(`group_${groupId}-slack_token`, { cache: false });
  } catch (err) {
    if ((err as { code?: unknown }).code === NOT_FOUND)
      throw new SlackNotConfiguredError("Slack のトークンがありません");
    throw err;
  }
};

export type SlackMember = {
  slackUserId: string;
  displayName: string;
  realName: string;
  image?: string;
};

type SlackUser = {
  id?: string;
  name?: string;
  real_name?: string;
  deleted?: boolean;
  is_bot?: boolean;
  is_app_user?: boolean;
  profile?: { real_name?: string; display_name?: string; image_72?: string };
};

/** Slackbot は is_bot が false で返る */
const SLACKBOT = "USLACKBOT";

/**
 * 通知を送れない人。無効にした人はサインインできず、ボットには DM を送れない (chat.postMessage の cannot_dm_bot)。
 * Slack の立場 (招待中やゲストなど) は Nocsis の関心ではないので見ない
 */
const cannotReceive = (user: SlackUser) =>
  user.deleted || user.is_bot || user.is_app_user || user.id === SLACKBOT;

const firstFilled = (...names: (string | undefined)[]) =>
  names.map((name) => name?.trim() ?? "").find((name) => name !== "") ?? "";

/** Slack が画面に出す名前。表示名があれば表示名、無ければ氏名 */
const displayNameOf = (user: SlackUser) =>
  firstFilled(
    user.profile?.display_name,
    user.profile?.real_name,
    user.real_name,
    user.name,
  );

/** 1回で読む人数。users.list のページ付けで Slack が勧める件数 */
const PAGE_SIZE = 200;

/** ワークスペースで通知を受け取れる人を、Slack が返す順に読む */
export const listSlackMembers = async (
  groupId: string,
): Promise<SlackMember[]> => {
  // 画面が待っているので、rate limit の解除は待たずに失敗にする
  const slack = new WebClient(await slackToken(groupId), {
    retryConfig: { retries: 2, factor: 2, minTimeout: 1_000 },
    rejectRateLimitedCalls: true,
    timeout: 10_000,
  });

  const members: SlackMember[] = [];
  let cursor: string | undefined;
  do {
    const page = await slack.users.list({ limit: PAGE_SIZE, cursor });
    for (const user of (page.members ?? []) as SlackUser[]) {
      if (!user.id || cannotReceive(user)) continue;
      members.push({
        slackUserId: user.id,
        displayName: displayNameOf(user),
        realName: firstFilled(user.profile?.real_name, user.real_name),
        image: user.profile?.image_72 || undefined,
      });
    }
    cursor = page.response_metadata?.next_cursor || undefined;
  } while (cursor);

  return members;
};
