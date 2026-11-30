import { WebClient } from "@slack/web-api";
import { FieldValue } from "firebase-admin/firestore";
import type { DocumentReference } from "firebase-admin/firestore";
import type { DateTime } from "luxon";

import { firestore } from "../clients/firebase.js";
import { AppConfig } from "../config/app_config.js";
import { isoDate } from "./dayduty_calc.js";
import {
  DaydutyNotConfiguredError,
  GroupNotFoundError,
  getDaydutyOfDay,
} from "./dayduty_service.js";
import { fetchSecret } from "./secret_manager_service.js";

/** gRPC の NOT_FOUND。Secret がない */
const NOT_FOUND = 5;

/** Slack のトークンがなく、通知を送れないグループ */
class SlackNotConfiguredError extends Error {}

const slackToken = async (groupId: string) => {
  try {
    // トークンを入れ直したとき、古いトークンで送り続けないよう毎回読む
    return await fetchSecret(`group_${groupId}-slack_token`, { cache: false });
  } catch (err) {
    if ((err as { code?: unknown }).code === NOT_FOUND)
      throw new SlackNotConfiguredError("Slack のトークンがありません");
    throw err;
  }
};

/**
 * 日直の通知の、今日送った相手。グループの設定とは分け、通知だけが読み書きする。
 * 要るのは今日の分だけなので、グループに1件だけ置き、日付が変われば書き換える
 */
const notificationRef = (groupId: string) =>
  firestore
    .collection("groups")
    .doc(groupId)
    .collection("notifications")
    .doc("dayduty");

/**
 * 今日まだ送っていない相手 (名簿の ID) を、送ったことにして返す。同時に動いても同じ相手に二重に送らないよう、送る前に書く
 */
const claimRecipients = (
  ref: DocumentReference,
  date: string,
  recipients: readonly string[],
): Promise<string[]> =>
  firestore.runTransaction(async (tx) => {
    const notified = (await tx.get(ref)).data() as
      | { date: string; sent: string[] }
      | undefined;
    const sent = notified?.date === date ? notified.sent : [];
    const pending = recipients.filter((r) => !sent.includes(r));
    if (pending.length > 0) {
      tx.set(ref, { date, sent: [...sent, ...pending] });
    }
    return pending;
  });

/**
 * 今日の日直を、その人と先生に Slack で知らせる。日直がいない日は送らない
 *
 * 再試行や手での再実行で何度動いてもよい。今日まだ送っていない相手にだけ送る。
 * 届かなかった相手は送っていないことに戻すので、次に動いたときにその相手にだけ送り直す
 */
export const notifyDayduty = async (
  groupId: string,
  now: DateTime<true>,
): Promise<void> => {
  const members = await getDaydutyOfDay(groupId, now);
  if (members.length === 0) return;

  const classmates = await firestore
    .collection("classmates")
    .where("group_id", "==", groupId)
    .get();
  const memberIds = new Set(members.map((m) => m.id));
  // 名簿の ID ごとの Slack の ID。Slack の ID がない人には送らない
  const slackUsers = new Map(
    classmates.docs
      .filter((doc) => memberIds.has(doc.id) || doc.get("role") === "teacher")
      .flatMap((doc) => {
        const id = doc.get("slackUserId");
        return typeof id === "string" && id !== ""
          ? [[doc.id, id] as const]
          : [];
      }),
  );

  // Job は 600 秒で打ち切るので、rate limit の解除は待たない。届かなかった相手は Job の再試行で送り直す
  const slack = new WebClient(await slackToken(groupId), {
    retryConfig: { retries: 2, factor: 2, minTimeout: 1_000 },
    rejectRateLimitedCalls: true,
    timeout: 10_000,
  });

  const ref = notificationRef(groupId);
  const date = isoDate(now.setZone(AppConfig.TIMEZONE));
  const pending = await claimRecipients(ref, date, [...slackUsers.keys()]);

  const names = members.map((m) => `${m.name}さん`).join("、");
  const failed: string[] = [];
  await Promise.all(
    pending.map(async (recipient) => {
      const channel = slackUsers.get(recipient) as string;
      try {
        await slack.chat.postMessage({
          channel,
          text: `今日の日直は、${names}です。`,
          icon_emoji: ":bust_in_silhouette:",
          username: "今日の日直",
        });
      } catch (err) {
        console.error("日直の通知を送れませんでした", {
          group: groupId,
          classmate: recipient,
          err,
        });
        failed.push(recipient);
      }
    }),
  );
  if (failed.length > 0) {
    await ref.update({ sent: FieldValue.arrayRemove(...failed) });
    throw new Error("日直の通知を送れなかった相手がいます");
  }
};

/**
 * 通知を止めていないすべてのグループに、今日の日直を知らせる。知らせられなかったグループの ID を返す
 */
export const notifyAllDayduty = async (
  now: DateTime<true>,
): Promise<string[]> => {
  const today = now.setZone(AppConfig.TIMEZONE);
  if (!today.isValid)
    throw new Error(`無効な日時です: ${today.invalidExplanation}`);
  const groups = await firestore.collection("groups").get();

  // 日直の開始日がないグループは、日直を使っていない
  const targets = groups.docs.filter(
    (group) =>
      group.get("dayduty_notification_enabled") !== false &&
      Boolean(group.get("dayduty_start_date")),
  );
  const results = await Promise.all(
    targets.map(async (group) => {
      try {
        await notifyDayduty(group.id, today);
        return [];
      } catch (err) {
        if (
          err instanceof DaydutyNotConfiguredError ||
          // 一覧を読んでから通知するまでの間に、グループが消えることがある
          err instanceof GroupNotFoundError ||
          err instanceof SlackNotConfiguredError
        ) {
          console.warn("日直を知らせられないグループを飛ばしました", {
            group: group.id,
            reason: err.message,
          });
          return [];
        }
        console.error("日直の通知に失敗しました", { group: group.id, err });
        return [group.id];
      }
    }),
  );
  return results.flat();
};
