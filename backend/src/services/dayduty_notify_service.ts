import { WebClient } from "@slack/web-api";
import { FieldValue } from "firebase-admin/firestore";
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

/** gRPC の ALREADY_EXISTS。その日の通知をもう送り始めている */
const ALREADY_EXISTS = 6;

/** Slack のトークンがなく、通知を送れないグループ */
class SlackNotConfiguredError extends Error {}

/** 送れなかった宛先がある。sent は、それでも送れた宛先の数 */
class DaydutyNotifyError extends Error {
  readonly sent: number;
  constructor(sent: number) {
    super("日直の通知を送れなかった宛先があります");
    this.sent = sent;
  }
}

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
 * 今日の日直を、その人と先生に Slack で知らせる。日直がいない日は送らない
 *
 * 送れない宛先があっても、ほかの宛先には送ってから失敗にする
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
  const recipients = new Set(
    classmates.docs
      .filter((doc) => memberIds.has(doc.id) || doc.get("role") === "teacher")
      .flatMap(slackUserOf),
  );

  // 一部の宛先に届いたグループは Job を再試行しても送り直さないので、ここで少しだけ再試行する。
  // Job は 600 秒で打ち切るので、rate limit の解除は待たない
  const slack = new WebClient(await slackToken(groupId), {
    retryConfig: { retries: 2, factor: 2, minTimeout: 1_000 },
    rejectRateLimitedCalls: true,
    timeout: 10_000,
  });
  const names = members.map((m) => `${m.name}さん`).join("、");
  const results = await Promise.allSettled(
    [...recipients].map(async (channel) => {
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
        throw err;
      }
    }),
  );
  if (results.some((result) => result.status === "rejected")) {
    throw new DaydutyNotifyError(
      results.filter((result) => result.status === "fulfilled").length,
    );
  }
};

/**
 * 通知を止めていないすべてのグループに、今日の日直を知らせる。知らせられなかったグループの ID を返す
 *
 * 再試行や手での再実行で何度動いてもよい。その日にまだ送り始めていないグループにだけ送る。
 * 誰にも届かなかったグループは、次に動いたときに送り直す
 */
export const notifyAllDayduty = async (
  now: DateTime<true>,
): Promise<string[]> => {
  const today = now.setZone(AppConfig.TIMEZONE);
  if (!today.isValid)
    throw new Error(`無効な日時です: ${today.invalidExplanation}`);
  const date = isoDate(today);
  const groups = await firestore.collection("groups").get();

  // 日直の開始日がないグループは、日直を使っていない
  const targets = groups.docs.filter(
    (group) =>
      group.get("dayduty_notification_enabled") !== false &&
      Boolean(group.get("dayduty_start_date")),
  );
  const results = await Promise.all(
    targets.map(async (group) => {
      const mark = group.ref.collection("dayduty_notifications").doc(date);
      // 再試行や手での再実行では送り済みのグループが多い。印を1件読むだけで終え、名簿などを読まない
      if ((await mark.get()).exists) return [];
      // 同時に動いても二重に送らないよう、送る前に印を create する
      try {
        await mark.create({ date, created_at: FieldValue.serverTimestamp() });
      } catch (err) {
        if ((err as { code?: unknown }).code === ALREADY_EXISTS) return [];
        console.error("日直の通知の印を書けませんでした", {
          group: group.id,
          err,
        });
        return [group.id];
      }

      try {
        await notifyDayduty(group.id, today);
        return [];
      } catch (err) {
        // 届いた宛先があれば、送り直すとその人に二重に届くので印を残す
        if (!(err instanceof DaydutyNotifyError && err.sent > 0)) {
          await mark.delete();
        }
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
