import { WebClient } from "@slack/web-api";
import type { DocumentReference } from "firebase-admin/firestore";
import type { DateTime } from "luxon";

import { firestore } from "../clients/firebase.js";
import { AppConfig } from "../config/app_config.js";
import { parseEvents } from "./calendar_event.js";
import { fetchCountdownEvents, isCountdownTarget } from "./countdown_event.js";
import { isoDate } from "./dayduty_calc.js";
import { getDisplayTitle } from "./event_display_title.js";
import { eventsToSlackBlock } from "./event_slack_blocks.js";
import { fetchGoogleCalendarEvents } from "./google_calendar_service.js";
import {
  channelFailureReason,
  recordNotificationResult,
} from "./notification_result_service.js";
import { SlackNotConfiguredError, slackToken } from "./slack_service.js";

type Group = {
  id: string;
  events_calendar_id: string;
  slack_event_channel_id: string;
};

/** 行事の通知を今日送ったか。日直の通知と同じく、グループに1件だけ置き、日付が変われば書き換える */
const notificationRef = (groupId: string) =>
  firestore
    .collection("groups")
    .doc(groupId)
    .collection("notifications")
    .doc("events");

/**
 * 今日まだ送っていなければ、送ったことにして true を返す。同時に動いても二重に送らないよう、送る前に書く
 */
const claim = (ref: DocumentReference, date: string): Promise<boolean> =>
  firestore.runTransaction(async (tx) => {
    if ((await tx.get(ref)).get("date") === date) return false;
    tx.set(ref, { date });
    return true;
  });

/**
 * 今日の行事と、カウントダウン中の行事を、グループの Slack のチャンネルに知らせる。どちらもない日は送らない
 *
 * 再試行や手での再実行で何度動いてもよい。今日送っていれば送らない。
 * 届かなかったときは送っていないことに戻すので、次に動いたときに送り直す
 */
export const notifyEvents = async (
  group: Group,
  now: DateTime<true>,
): Promise<void> => {
  const from = now.startOf("day");
  const to = now.plus({ day: 1 }).startOf("day");

  const today = await fetchGoogleCalendarEvents(group.events_calendar_id, {
    timeMin: from,
    timeMax: to,
    singleEvents: true,
    orderBy: "startTime",
  });
  const countdown = await fetchCountdownEvents(group.events_calendar_id);

  const events = parseEvents(today.items ?? []);
  const countdownEvents = parseEvents(
    countdown.items?.filter((e) => isCountdownTarget(e, now)) ?? [],
  );
  if (events.length === 0 && countdownEvents.length === 0) return;

  // Job は 600 秒で打ち切るので、rate limit の解除は待たない。届かなかったときは Job の再試行で送り直す
  const slack = new WebClient(await slackToken(group.id), {
    retryConfig: { retries: 2, factor: 2, minTimeout: 1_000 },
    rejectRateLimitedCalls: true,
    timeout: 10_000,
  });

  const ref = notificationRef(group.id);
  const date = isoDate(from);
  if (!(await claim(ref, date))) return;

  const result = { date, channel_id: group.slack_event_channel_id };
  try {
    await slack.chat.postMessage({
      channel: group.slack_event_channel_id,
      username: "イベントBot",
      icon_emoji: ":date:",
      // OS の通知に出る、装飾のない短い文
      text: events.map((e) => getDisplayTitle(e, from)).join(", "),
      blocks: eventsToSlackBlock(events, countdownEvents, from),
      unfurl_links: false,
      unfurl_media: false,
    });
  } catch (err) {
    await ref.delete();
    await recordNotificationResult(group.id, "events", {
      ...result,
      failed: true,
      reason: channelFailureReason(err),
    });
    throw err;
  }
  await recordNotificationResult(group.id, "events", {
    ...result,
    failed: false,
  });
};

/**
 * 行事の通知を止めておらず、知らせるチャンネルがあるすべてのグループに、今日の行事を知らせる。知らせられなかったグループの ID を返す
 */
export const notifyAllEvents = async (
  now: DateTime<true>,
): Promise<string[]> => {
  const today = now.setZone(AppConfig.TIMEZONE);
  if (!today.isValid)
    throw new Error(`無効な日時です: ${today.invalidExplanation}`);
  const groups = await firestore.collection("groups").get();

  const targets = groups.docs.filter(
    (group) =>
      group.get("event_notification_enabled") !== false &&
      Boolean(group.get("slack_event_channel_id")),
  );
  const results = await Promise.all(
    targets.map(async (group) => {
      try {
        await notifyEvents(
          {
            id: group.id,
            events_calendar_id: group.get("events_calendar_id"),
            slack_event_channel_id: group.get("slack_event_channel_id"),
          },
          today,
        );
        return [];
      } catch (err) {
        if (err instanceof SlackNotConfiguredError) {
          console.warn("行事を知らせられないグループを飛ばしました", {
            group: group.id,
            reason: err.message,
          });
          return [];
        }
        console.error("行事の通知に失敗しました", { group: group.id, err });
        return [group.id];
      }
    }),
  );
  return results.flat();
};
