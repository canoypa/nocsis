import { firestore } from "../clients/firebase.js";
import { collection, type Doc } from "../firestore/collection.js";
import {
  notificationResults,
  type SendFailureReason,
} from "../firestore/schema.js";

export type NotificationKind = "dayduty" | "events";
export type NotificationResult = Doc<typeof notificationResults>;

export const resultsOf = (groupId: string) =>
  collection(notificationResults, { groupId });

/**
 * 送った結果を、前の結果に替えて置く。
 * 置けなくても投げない。結果は画面に出すためのもので、置けないことで送り直しや Slack のエラーのログを妨げない
 */
export const recordNotificationResult = async (
  groupId: string,
  kind: NotificationKind,
  result: NotificationResult,
) => {
  try {
    await resultsOf(groupId).doc(kind).set(result);
  } catch (err) {
    console.error("通知を送った結果を置けませんでした", { groupId, kind, err });
  }
};

/**
 * 日直の通知を送った結果を、同じ日の前の結果に重ねて置く。
 * 送り直しや同時に動いた分は一部の相手にしか送らないので、その分だけで置き換えると、まだ届いていない相手が結果から消える。
 * 置けなくても投げないのは recordNotificationResult と同じ
 */
export const recordDaydutyResult = async (
  groupId: string,
  date: string,
  {
    sent,
    failed,
  }: {
    /** 今回送ろうとした相手 */
    sent: readonly string[];
    /** そのうち届かなかった相手と理由 */
    failed: ReadonlyMap<string, SendFailureReason>;
  },
) => {
  const ref = resultsOf(groupId).doc("dayduty");
  try {
    await firestore.runTransaction(async (tx) => {
      const previous = (await tx.get(ref)).data();
      // 今回送り直した相手は、今回の結果で決まる
      const stillFailed =
        previous?.date === date && previous.failed
          ? (previous.failed_member_ids ?? []).filter(
              (id) => !sent.includes(id),
            )
          : [];
      const failedIds = [...stillFailed, ...failed.keys()];
      if (failedIds.length === 0) {
        tx.set(ref, { date, failed: false });
        return;
      }
      const reasons = new Set(failed.values());
      if (stillFailed.length > 0) reasons.add(previous?.reason ?? "unknown");
      tx.set(ref, {
        date,
        failed: true,
        // 相手ごとに理由が違えば、1つの理由として書けない
        reason: reasons.size === 1 ? [...reasons][0] : "unknown",
        failed_member_ids: failedIds,
      });
    });
  } catch (err) {
    console.error("通知を送った結果を置けませんでした", {
      groupId,
      kind: "dayduty",
      err,
    });
  }
};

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
  // Slack app の設定で、DM を受け取るタブ (Messages tab) を止めている
  "messages_tab_disabled",
]);

const slackErrorOf = (err: unknown) =>
  String((err as { data?: { error?: unknown } } | undefined)?.data?.error);

/** チャンネルに送れなかった理由。分からないものは unknown */
export const channelFailureReason = (err: unknown): SendFailureReason =>
  channelReasons.get(slackErrorOf(err)) ?? "unknown";

/** DM を送れなかった理由。分からないものは unknown */
export const dmFailureReason = (err: unknown): SendFailureReason =>
  dmErrors.has(slackErrorOf(err)) ? "cannot_dm" : "unknown";
