import { WebClient } from "@slack/web-api";
import { FieldValue } from "firebase-admin/firestore";
import type { DocumentReference } from "firebase-admin/firestore";
import type { DateTime } from "luxon";

import { firestore } from "../clients/firebase.js";
import { AppConfig } from "../config/app_config.js";
import type { SendFailureReason } from "../firestore/schema.js";
import { isoDate } from "./dayduty_calc.js";
import {
  DaydutyNotConfiguredError,
  GroupNotFoundError,
  getDaydutyOfDay,
} from "./dayduty_service.js";
import {
  dmFailureReason,
  recordNotificationResult,
} from "./notification_result_service.js";
import { slackUserIdsOf } from "./slack_link_service.js";
import { SlackNotConfiguredError, slackToken } from "./slack_service.js";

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
 * 今日まだ送っていない相手を、送ったことにして返す。同時に動いても同じ相手に二重に送らないよう、送る前に書く。
 * 送った記録はメンバーの ID で持つ (Slack の ID は人を名指すので置かない)。
 * 同じ Slack の人に結びつくメンバーはまとめて1人と数え、その誰かに送ってあれば送らない。
 * 送るときは、まとまりの最初の人に送ったと書く
 */
const claimRecipients = (
  ref: DocumentReference,
  date: string,
  recipients: readonly (readonly string[])[],
): Promise<string[]> =>
  firestore.runTransaction(async (tx) => {
    const notified = (await tx.get(ref)).data() as
      | { date: string; sent: string[] }
      | undefined;
    const sent = notified?.date === date ? notified.sent : [];
    const pending = recipients
      .filter((classmates) => !classmates.some((c) => sent.includes(c)))
      .map(([first]) => first);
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
  const slackUsers = await slackUserIdsOf(
    groupId,
    classmates.docs.filter(
      (doc) => memberIds.has(doc.id) || doc.get("role") === "teacher",
    ),
  );

  // Job は 600 秒で打ち切るので、rate limit の解除は待たない。届かなかった相手は Job の再試行で送り直す
  const slack = new WebClient(await slackToken(groupId), {
    retryConfig: { retries: 2, factor: 2, minTimeout: 1_000 },
    rejectRateLimitedCalls: true,
    timeout: 10_000,
  });

  const ref = notificationRef(groupId);
  const date = isoDate(now.setZone(AppConfig.TIMEZONE));
  // 日直と先生が同じ Slack の人のときは、1回だけ送る
  const classmatesOf = Map.groupBy(
    slackUsers.keys(),
    (classmate) => slackUsers.get(classmate) as string,
  );
  const pending = await claimRecipients(ref, date, [...classmatesOf.values()]);

  if (pending.length === 0) return;

  const names = members.map((m) => `${m.name}さん`).join("、");
  const failed: string[] = [];
  const reasons = new Set<SendFailureReason>();
  await Promise.all(
    pending.map(async (recipient) => {
      try {
        await slack.chat.postMessage({
          channel: slackUsers.get(recipient) as string,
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
        reasons.add(dmFailureReason(err));
      }
    }),
  );
  await recordNotificationResult(
    groupId,
    "dayduty",
    failed.length === 0
      ? { date, failed: false }
      : {
          date,
          failed: true,
          // 相手ごとに理由が違えば、1つの理由として書けない
          reason: reasons.size === 1 ? [...reasons][0] : "unknown",
          failed_member_ids: failed,
        },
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

  const targets = groups.docs.filter(
    (group) => group.get("dayduty_notification_enabled") !== false,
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
