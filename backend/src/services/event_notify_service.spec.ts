import { DateTime } from "luxon";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { firestore } from "../clients/firebase.js";
import { notifyAllEvents, notifyEvents } from "./event_notify_service.js";
import { type EventInput, createEvent, replaceEvent } from "./event_service.js";
import { readIntegrationToken } from "./token_vault_service.js";

const { postMessage } = vi.hoisted(() => ({ postMessage: vi.fn() }));

// Slack は外のサービス。トークンの復号に要る鍵も外 (Secret Manager) にあるので、
// 画面で登録したトークンを読むところを差し替える
vi.mock("@slack/web-api", () => ({
  WebClient: class {
    chat: { postMessage: (args: unknown) => unknown };
    constructor(token: string) {
      this.chat = { postMessage: (args) => postMessage(token, args) };
    }
  },
}));
vi.mock("./token_vault_service.js", () => ({
  readIntegrationToken: vi.fn(),
}));

const GROUP_ID = "test_group_events";
const OTHER_GROUP_ID = "test_group_events_other";
const group = {
  id: GROUP_ID,
  slack_event_channel_id: "channel_events",
};
const notification = firestore
  .collection("groups")
  .doc(GROUP_ID)
  .collection("notifications")
  .doc("events");
const result = firestore
  .collection("groups")
  .doc(GROUP_ID)
  .collection("notification_results")
  .doc("events");

/** @slack/web-api が Slack の失敗を伝える形 */
const slackError = (error: string) =>
  Object.assign(new Error(error), { data: { ok: false, error } });

const jst = (iso: string) => {
  const date = DateTime.fromISO(iso, { zone: "Asia/Tokyo" });
  if (!date.isValid) throw new Error(`無効な日付です: ${iso}`);
  return date;
};
const NOW = jst("2025-01-10T07:00:00");

const sportsDay = {
  title: "運動会",
  start: { dateTime: "2025-01-10T09:00:00+09:00" },
  end: { dateTime: "2025-01-10T15:00:00+09:00" },
};
const graduation = {
  title: "卒業式",
  description: "countdown",
  start: { date: "2025-01-13" },
  end: { date: "2025-01-14" },
};

const putEvents = (...events: EventInput[]) =>
  Promise.all(events.map((event) => createEvent(GROUP_ID, event)));

const clearEvents = () =>
  firestore.recursiveDelete(firestore.collection(`groups/${GROUP_ID}/events`));

describe("行事の通知", () => {
  beforeEach(() => {
    vi.mocked(readIntegrationToken).mockImplementation(
      async (groupId) => `token:${groupId}`,
    );
    postMessage.mockResolvedValue({ ok: true });
  });

  afterEach(async () => {
    await clearEvents();
    await notification.delete();
    await result.delete();
  });

  it("今日の行事とカウントダウン中の行事を、グループのチャンネルに1通で知らせること", async () => {
    await putEvents(graduation, sportsDay);

    await notifyEvents(group, NOW);

    expect(postMessage).toHaveBeenCalledTimes(1);
    const [token, message] = postMessage.mock.calls[0];
    expect(token).toBe(`token:${GROUP_ID}`);
    expect(message).toMatchObject({
      channel: "channel_events",
      username: "イベントBot",
      icon_emoji: ":date:",
      text: "運動会",
      unfurl_links: false,
      unfurl_media: false,
    });
    expect(message.blocks).toContainEqual(
      expect.objectContaining({
        text: expect.objectContaining({ text: "*卒業式* まであと 3 日！" }),
      }),
    );
  });

  it("繰り返す行事は、次の回だけをカウントダウンすること", async () => {
    await putEvents({
      ...sportsDay,
      description: "countdown",
      recurrence: "RRULE:FREQ=WEEKLY;BYDAY=FR",
    });

    await notifyEvents(group, NOW);

    const { text, blocks } = postMessage.mock.calls[0][1];
    expect(text).toBe("運動会");
    expect(JSON.stringify(blocks).match(/まであと \d+ 日/g)).toEqual([
      "まであと 7 日",
    ]);
  });

  it("その回だけにカウントダウンを付けたら、その回をカウントダウンすること", async () => {
    const { id } = await createEvent(GROUP_ID, {
      ...sportsDay,
      recurrence: "RRULE:FREQ=WEEKLY;BYDAY=FR",
    });
    await replaceEvent(
      GROUP_ID,
      id.replace("20250110", "20250124"),
      {
        ...graduation,
        start: { date: "2025-01-24" },
        end: { date: "2025-01-25" },
      },
      "this",
    );

    await notifyEvents(group, NOW);

    expect(JSON.stringify(postMessage.mock.calls[0][1].blocks)).toContain(
      "*卒業式* まであと 14 日！",
    );
  });

  it("次の回がまだカウントダウンの期間の前でも、期間に入った後の回をカウントダウンすること", async () => {
    const { id } = await createEvent(GROUP_ID, {
      ...sportsDay,
      description: "countdown.before=3day",
      recurrence: "RRULE:FREQ=WEEKLY;BYDAY=FR",
    });
    await replaceEvent(
      GROUP_ID,
      id.replace("20250110", "20250124"),
      {
        ...graduation,
        start: { date: "2025-01-24" },
        end: { date: "2025-01-25" },
      },
      "this",
    );

    await notifyEvents(group, NOW);

    expect(
      JSON.stringify(postMessage.mock.calls[0][1].blocks).match(
        /まであと \d+ 日/g,
      ),
    ).toEqual(["まであと 14 日"]);
  });

  it("終わりのない毎日の行事で、過ぎた回だけにカウントダウンが付いていても、今日の行事を知らせること", async () => {
    const { id } = await createEvent(GROUP_ID, {
      ...sportsDay,
      start: { dateTime: "2025-01-09T09:00:00+09:00" },
      end: { dateTime: "2025-01-09T15:00:00+09:00" },
      recurrence: "RRULE:FREQ=DAILY",
    });
    await replaceEvent(
      GROUP_ID,
      id,
      {
        ...graduation,
        start: { date: "2025-01-09" },
        end: { date: "2025-01-10" },
      },
      "this",
    );

    await notifyEvents(group, NOW);

    expect(postMessage.mock.calls[0][1].text).toBe("運動会");
  });

  it("今日の行事もカウントダウン中の行事もない日は送らないこと", async () => {
    await putEvents({ ...graduation, description: "countdown.before=1day" });

    await notifyEvents(group, NOW);

    expect(postMessage).not.toHaveBeenCalled();
    expect((await notification.get()).exists).toBe(false);
  });

  it("同じ日にもう一度動いても、二重に送らないこと", async () => {
    await putEvents(sportsDay);

    await notifyEvents(group, NOW);
    await notifyEvents(group, NOW.plus({ minutes: 10 }));

    expect(postMessage).toHaveBeenCalledTimes(1);
    expect((await notification.get()).data()).toEqual({ date: "2025-01-10" });
  });

  it("次の日には、また送ること", async () => {
    await putEvents({ ...sportsDay, recurrence: "RRULE:FREQ=DAILY" });

    await notifyEvents(group, NOW);
    await notifyEvents(group, NOW.plus({ days: 1 }));

    expect(postMessage).toHaveBeenCalledTimes(2);
  });

  it("届かなかったときは、送っていないことに戻し、次に動いたときに送り直すこと", async () => {
    await putEvents(sportsDay);
    postMessage.mockRejectedValueOnce(new Error("Slack が落ちている"));

    await expect(notifyEvents(group, NOW)).rejects.toThrow(
      "Slack が落ちている",
    );
    expect((await notification.get()).exists).toBe(false);

    await notifyEvents(group, NOW);
    expect(postMessage).toHaveBeenCalledTimes(2);
  });

  it("送れたことを、送った日と送り先のチャンネルとともに記録すること", async () => {
    await putEvents(sportsDay);

    await notifyEvents(group, NOW);

    expect((await result.get()).data()).toEqual({
      date: "2025-01-10",
      failed: false,
      channel_id: "channel_events",
    });
  });

  it.each([
    ["not_in_channel", "not_in_channel"],
    ["is_archived", "archived"],
    ["restricted_action", "restricted"],
    ["posting_to_channel_denied", "restricted"],
    ["invalid_auth", "unknown"],
  ])(
    "Slack が %s を返して送れなかったら、理由を %s として記録すること",
    async (error, reason) => {
      await putEvents(sportsDay);
      postMessage.mockRejectedValueOnce(slackError(error));

      await expect(notifyEvents(group, NOW)).rejects.toThrow(error);

      expect((await result.get()).data()).toEqual({
        date: "2025-01-10",
        failed: true,
        reason,
        channel_id: "channel_events",
      });
    },
  );

  it("送り直して届いたら、送れなかった記録を送れた記録に替えること", async () => {
    await putEvents(sportsDay);
    postMessage.mockRejectedValueOnce(slackError("not_in_channel"));

    await expect(notifyEvents(group, NOW)).rejects.toThrow();
    await notifyEvents(group, NOW);

    expect((await result.get()).get("failed")).toBe(false);
  });

  it("送らない日は、前の結果を残すこと", async () => {
    await putEvents(sportsDay);
    postMessage.mockRejectedValueOnce(slackError("not_in_channel"));
    await expect(notifyEvents(group, NOW)).rejects.toThrow();

    await clearEvents();
    await notifyEvents(group, NOW.plus({ days: 1 }));

    expect((await result.get()).get("reason")).toBe("not_in_channel");
  });
});

describe("すべてのグループへの行事の通知", () => {
  const groups = firestore.collection("groups");

  beforeEach(async () => {
    vi.mocked(readIntegrationToken).mockImplementation(
      async (groupId) => `token:${groupId}`,
    );
    postMessage.mockResolvedValue({ ok: true });
    await createEvent(GROUP_ID, sportsDay);
    await createEvent(OTHER_GROUP_ID, sportsDay);

    await groups.doc(GROUP_ID).set({
      name: "Test Group",
      slack_event_channel_id: "channel_events",
    });
    await groups.doc(OTHER_GROUP_ID).set({
      name: "Other Group",
      slack_event_channel_id: "channel_other",
    });
  });

  afterEach(async () => {
    for (const id of [GROUP_ID, OTHER_GROUP_ID]) {
      await firestore.recursiveDelete(groups.doc(id).collection("events"));
      await groups.doc(id).collection("notifications").doc("events").delete();
      await groups.doc(id).delete();
    }
  });

  const channels = () =>
    postMessage.mock.calls.map(([, message]) => message.channel);

  it("行事を知らせるチャンネルがあるグループに知らせること", async () => {
    await groups.doc(OTHER_GROUP_ID).update({ slack_event_channel_id: "" });

    const failed = await notifyAllEvents(NOW);

    expect(failed).not.toContain(GROUP_ID);
    expect(channels()).toContain("channel_events");
    expect(channels()).not.toContain("channel_other");
  });

  it("イベントの通知を切ったグループには知らせないこと", async () => {
    await groups
      .doc(OTHER_GROUP_ID)
      .update({ event_notification_enabled: false });

    await notifyAllEvents(NOW);

    expect(channels()).toContain("channel_events");
    expect(channels()).not.toContain("channel_other");
  });

  it("Slack と連携していないグループは、失敗にせず飛ばすこと", async () => {
    vi.mocked(readIntegrationToken).mockImplementation(async (groupId) =>
      groupId === OTHER_GROUP_ID ? undefined : `token:${groupId}`,
    );

    const failed = await notifyAllEvents(NOW);

    expect(failed).not.toContain(OTHER_GROUP_ID);
    expect(channels()).toContain("channel_events");
  });

  it("知らせられなかったグループの ID を返し、ほかのグループには知らせること", async () => {
    postMessage.mockImplementation(async (_token, message) => {
      if (message.channel === "channel_other") throw new Error("届かない");
      return { ok: true };
    });

    const failed = await notifyAllEvents(NOW);

    expect(failed).toContain(OTHER_GROUP_ID);
    expect(failed).not.toContain(GROUP_ID);
    expect(channels()).toContain("channel_events");
  });

  it("無効な日時では動かないこと", async () => {
    await expect(
      notifyAllEvents(DateTime.invalid("test") as unknown as DateTime<true>),
    ).rejects.toThrow("無効な日時です");
  });
});
