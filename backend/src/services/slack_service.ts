import { WebClient } from "@slack/web-api";

import { fetchSecret } from "./secret_manager_service.js";
import { readIntegrationToken } from "./token_vault_service.js";

/** gRPC の NOT_FOUND。Secret がない */
const NOT_FOUND = 5;

/** Slack のトークンがなく、Slack と連携していないグループ */
export class SlackNotConfiguredError extends Error {}

/**
 * グループの Slack のトークン。画面で登録したものを先に見て、無ければ Secret Manager に手で入れたものを読む
 */
export const slackToken = async (groupId: string) => {
  const token =
    (await readIntegrationToken(groupId, "slack")) ??
    (await legacySlackToken(groupId));
  if (!token) throw new SlackNotConfiguredError("Slack のトークンがありません");
  return token;
};

// TODO(#2116): 全グループが画面で登録し直したら、Secret Manager から読むのをやめる
/** Secret Manager に手で入れたトークン。無ければ undefined */
export const legacySlackToken = async (groupId: string) => {
  try {
    // トークンを入れ直したとき、古いトークンを使い続けないよう毎回読む
    return await fetchSecret(`group_${groupId}-slack_token`, { cache: false });
  } catch (err) {
    if ((err as { code?: unknown }).code === NOT_FOUND) return undefined;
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

export type SlackChannel = { id: string; name: string; isMember: boolean };

/** 1回で読むチャンネルの数。conversations.list のページ付けで Slack が勧める件数 */
const CHANNEL_PAGE_SIZE = 200;

/** ワークスペースの公開チャンネルを、アーカイブしたものを除いて Slack が返す順に読む */
export const listSlackChannels = async (
  groupId: string,
): Promise<SlackChannel[]> => {
  // 画面が待っているので、rate limit の解除は待たずに失敗にする
  const slack = new WebClient(await slackToken(groupId), {
    retryConfig: { retries: 2, factor: 2, minTimeout: 1_000 },
    rejectRateLimitedCalls: true,
    timeout: 10_000,
  });

  const channels: SlackChannel[] = [];
  let cursor: string | undefined;
  do {
    const page = await slack.conversations.list({
      types: "public_channel",
      exclude_archived: true,
      limit: CHANNEL_PAGE_SIZE,
      cursor,
    });
    for (const channel of page.channels ?? []) {
      if (channel.id && channel.name) {
        channels.push({
          id: channel.id,
          name: channel.name,
          isMember: channel.is_member === true,
        });
      }
    }
    cursor = page.response_metadata?.next_cursor || undefined;
  } while (cursor);

  return channels;
};

export type SlackTokenCheck =
  | { authenticated: false }
  | {
      authenticated: true;
      workspace: { id: string; name: string; url: string; icon?: string };
      botName: string;
      /** Nocsis が使う権限のそれぞれを持つか */
      scopes: {
        chatWrite: boolean;
        chatWriteCustomize: boolean;
        usersRead: boolean;
        channelsRead: boolean;
        teamRead: boolean;
      };
    };

/** トークンが使えないことを表す、auth.test の失敗 */
export const UNAUTHENTICATED = new Set([
  "invalid_auth",
  "not_authed",
  "token_revoked",
  "token_expired",
  "account_inactive",
  "not_allowed_token_type",
]);

const slackErrorOf = (err: unknown) =>
  (err as { data?: { error?: unknown } }).data?.error;

/**
 * トークンが使えるかと、どのワークスペースのどのボットで、Nocsis が使う権限のどれを持つかを Slack に問い合わせる。
 * ワークスペースのアイコンは、team:read があるときだけ読む
 */
export const checkSlackToken = async (
  token: string,
): Promise<SlackTokenCheck> => {
  // 画面が待っているので、rate limit の解除は待たずに失敗にする
  const slack = new WebClient(token, {
    retryConfig: { retries: 2, factor: 2, minTimeout: 1_000 },
    rejectRateLimitedCalls: true,
    timeout: 10_000,
  });

  let identity: Awaited<ReturnType<typeof slack.auth.test>>;
  try {
    identity = await slack.auth.test();
  } catch (err) {
    if (UNAUTHENTICATED.has(String(slackErrorOf(err)))) {
      return { authenticated: false };
    }
    throw err;
  }

  const granted = new Set(identity.response_metadata?.scopes ?? []);
  const scopes = {
    chatWrite: granted.has("chat:write"),
    chatWriteCustomize: granted.has("chat:write.customize"),
    usersRead: granted.has("users:read"),
    channelsRead: granted.has("channels:read"),
    teamRead: granted.has("team:read"),
  };

  return {
    authenticated: true,
    workspace: {
      id: identity.team_id ?? "",
      name: identity.team ?? "",
      url: identity.url ?? "",
      icon: scopes.teamRead ? await teamIconOf(slack) : undefined,
    },
    botName: identity.user ?? "",
    scopes,
  };
};

/** アイコンは無くても困らないので、読めなければ出さない */
const teamIconOf = async (slack: WebClient) => {
  try {
    const { team } = await slack.team.info();
    return team?.icon?.image_68 || undefined;
  } catch (err) {
    console.warn("Slack のワークスペースのアイコンを読めませんでした", {
      error: slackErrorOf(err),
    });
    return undefined;
  }
};
