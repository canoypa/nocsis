import { collection, type Doc } from "../firestore/collection.js";
import {
  notificationResults,
  type SendFailureReason,
} from "../firestore/schema.js";

export type NotificationKind = "dayduty" | "events";
export type NotificationResult = Doc<typeof notificationResults>;

export const resultsOf = (groupId: string) =>
  collection(notificationResults, { groupId });

/** 送った結果を、前の結果に替えて置く */
export const recordNotificationResult = (
  groupId: string,
  kind: NotificationKind,
  result: NotificationResult,
) => resultsOf(groupId).doc(kind).set(result);

/** 通知の種類ごとの、最後に送った結果。まだ送っていなければ無い */
export const notificationResultsOf = async (
  groupId: string,
): Promise<Partial<Record<NotificationKind, NotificationResult>>> => {
  const docs = await resultsOf(groupId).get();
  return Object.fromEntries(docs.docs.map((doc) => [doc.id, doc.data()]));
};

/** 送った結果をすべて消す。トークンを替えると、前のトークンで送れなかった理由は当てはまらない */
export const clearNotificationResults = async (groupId: string) => {
  const docs = await resultsOf(groupId).get();
  await Promise.all(docs.docs.map((doc) => doc.ref.delete()));
};

/** chat.postMessage がチャンネルについて返すエラーのうち、管理者が直し方を分かるもの */
const channelReasons = new Map<string, SendFailureReason>([
  ["not_in_channel", "not_in_channel"],
  ["is_archived", "archived"],
  ["restricted_action", "restricted"],
  ["restricted_action_read_only_channel", "restricted"],
  ["restricted_action_thread_only_channel", "restricted"],
  ["restricted_action_non_threadable_channel", "restricted"],
  ["posting_to_channel_denied", "restricted"],
]);

/** DM を開けないときに Slack が返すもの。相手が無効にされた、ボットである、DM を許していない、など */
const dmErrors = new Set([
  "channel_not_found",
  "cannot_dm_bot",
  "user_not_found",
]);

const slackErrorOf = (err: unknown) =>
  String((err as { data?: { error?: unknown } }).data?.error);

/** チャンネルに送れなかった理由。分からないものは unknown */
export const channelFailureReason = (err: unknown): SendFailureReason =>
  channelReasons.get(slackErrorOf(err)) ?? "unknown";

/** DM を送れなかった理由。分からないものは unknown */
export const dmFailureReason = (err: unknown): SendFailureReason =>
  dmErrors.has(slackErrorOf(err)) ? "cannot_dm" : "unknown";
