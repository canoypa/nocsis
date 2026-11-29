import { WebClient } from "@slack/web-api";
import { FieldValue } from "firebase-admin/firestore";
import type { DocumentReference } from "firebase-admin/firestore";
import type { DateTime } from "luxon";

import { firestore } from "../clients/firebase.js";
import { AppConfig } from "../config/app_config.js";
import { isoDate } from "./dayduty_calc.js";
import {
  DaydutyNotConfiguredError,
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
 * 今日まだ送っていない宛先を、送ったことにして返す。同時に動いても同じ宛先に二重に送らないよう、送る前に書く
 *
 * 送ったかどうかはグループに今日の分だけ持つ。日付が変われば前の日の分は要らないので、書き換える
 */
const claimRecipients = (
  group: DocumentReference,
  date: string,
  recipients: readonly string[],
): Promise<string[]> =>
  firestore.runTransaction(async (tx) => {
    const notified = (await tx.get(group)).get("dayduty_notified") as
      | { date: string; sent: string[] }
      | undefined;
    const sent = notified?.date === date ? notified.sent : [];
    const pending = recipients.filter((r) => !sent.includes(r));
    if (pending.length > 0) {
      tx.update(group, {
        dayduty_notified: { date, sent: [...sent, ...pending] },
      });
    }
    return pending;
  });

/**
 * 今日の日直を、その人と先生に Slack で知らせる。日直がいない日は送らない
 *
 * 再試行や手での再実行で何度動いてもよい。今日まだ送っていない宛先にだけ送る。
 * 届かなかった宛先は送っていないことに戻すので、次に動いたときにその宛先にだけ送り直す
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
  const slackUserOf = (doc: FirebaseFirestore.DocumentSnapshot) => {
    const id = doc.get("slackUserId");
    return typeof id === "string" && id !== "" ? [id] : [];
  };
  const memberIds = new Set(members.map((m) => m.id));
  const recipients = [
    ...new Set(
      classmates.docs
        .filter((doc) => memberIds.has(doc.id) || doc.get("role") === "teacher")
        .flatMap(slackUserOf),
    ),
  ];

  // Job は 600 秒で打ち切るので、rate limit の解除は待たない。届かなかった宛先は Job の再試行で送り直す
  const slack = new WebClient(await slackToken(groupId), {
    retryConfig: { retries: 2, factor: 2, minTimeout: 1_000 },
    rejectRateLimitedCalls: true,
    timeout: 10_000,
  });

  const group = firestore.collection("groups").doc(groupId);
  const date = isoDate(now.setZone(AppConfig.TIMEZONE));
  const pending = await claimRecipients(group, date, recipients);

  const names = members.map((m) => `${m.name}さん`).join("、");
  const failed: string[] = [];
  await Promise.all(
    pending.map(async (channel) => {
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
          slackUserId: channel,
          err,
        });
        failed.push(channel);
      }
    }),
  );
  if (failed.length > 0) {
    await group.update({
      "dayduty_notified.sent": FieldValue.arrayRemove(...failed),
    });
    throw new Error("日直の通知を送れなかった宛先があります");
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
