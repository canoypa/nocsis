import { DateTime } from "luxon";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { firestore } from "../clients/firebase.js";
import { notifyAllEvents, notifyEvents } from "./event_notify_service.js";
import { fetchGoogleCalendarEvents } from "./google_calendar_service.js";
import { readIntegrationToken } from "./token_vault_service.js";

const { postMessage } = vi.hoisted(() => ({ postMessage: vi.fn() }));

// Slack・Google カレンダーは外のサービス。トークンの復号に要る鍵も外 (Secret Manager) にあるので、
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
vi.mock("./google_calendar_service.js", () => ({
  fetchGoogleCalendarEvents: vi.fn(),
}));

const GROUP_ID = "test_group_events";
const OTHER_GROUP_ID = "test_group_events_other";
const group = {
  id: GROUP_ID,
  events_calendar_id: "calendar_events",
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
  summary: "運動会",
  start: { dateTime: "2025-01-10T09:00:00+09:00" },
  end: { dateTime: "2025-01-10T15:00:00+09:00" },
};
const graduation = {
  summary: "卒業式",
  description: "countdown",
  start: { date: "2025-01-13" },
  end: { date: "2025-01-14" },
};

/** カレンダーに、今日の行事とカウントダウンの行事を置く */
const putCalendar = ({
  today = [],
  countdown = [],
}: {
  today?: object[];
  countdown?: object[];
}) =>
  vi
    .mocked(fetchGoogleCalendarEvents)
    .mockImplementation(async (_calendarId, params) => ({
      items: params.q === "countdown" ? countdown : today,
    }));

describe("行事の通知", () => {
  beforeEach(() => {
    vi.mocked(readIntegrationToken).mockImplementation(
      async (groupId) => `token:${groupId}`,
    );
    postMessage.mockResolvedValue({ ok: true });
  });

  afterEach(async () => {
    await notification.delete();
    await result.delete();
  });

  it("今日の行事とカウントダウン中の行事を、グループのチャンネルに1通で知らせること", async () => {
    putCalendar({ today: [sportsDay], countdown: [graduation] });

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

  it("今日の行事もカウントダウン中の行事もない日は送らないこと", async () => {
    putCalendar({
      countdown: [{ ...graduation, description: "countdown.before=1day" }],
    });

    await notifyEvents(group, NOW);

    expect(postMessage).not.toHaveBeenCalled();
    expect((await notification.get()).exists).toBe(false);
  });

  it("同じ日にもう一度動いても、二重に送らないこと", async () => {
    putCalendar({ today: [sportsDay] });

    await notifyEvents(group, NOW);
    await notifyEvents(group, NOW.plus({ minutes: 10 }));

    expect(postMessage).toHaveBeenCalledTimes(1);
    expect((await notification.get()).data()).toEqual({ date: "2025-01-10" });
  });

  it("次の日には、また送ること", async () => {
    putCalendar({ today: [sportsDay] });

    await notifyEvents(group, NOW);
    await notifyEvents(group, NOW.plus({ days: 1 }));

    expect(postMessage).toHaveBeenCalledTimes(2);
  });

  it("届かなかったときは、送っていないことに戻し、次に動いたときに送り直すこと", async () => {
    putCalendar({ today: [sportsDay] });
    postMessage.mockRejectedValueOnce(new Error("Slack が落ちている"));

    await expect(notifyEvents(group, NOW)).rejects.toThrow(
      "Slack が落ちている",
    );
    expect((await notification.get()).exists).toBe(false);

    await notifyEvents(group, NOW);
    expect(postMessage).toHaveBeenCalledTimes(2);
  });

  it("送れたことを、送った日と送り先のチャンネルとともに記録すること", async () => {
    putCalendar({ today: [sportsDay] });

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
      putCalendar({ today: [sportsDay] });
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
    putCalendar({ today: [sportsDay] });
    postMessage.mockRejectedValueOnce(slackError("not_in_channel"));

    await expect(notifyEvents(group, NOW)).rejects.toThrow();
    await notifyEvents(group, NOW);

    expect((await result.get()).get("failed")).toBe(false);
  });

  it("送らない日は、前の結果を残すこと", async () => {
    putCalendar({ today: [sportsDay] });
    postMessage.mockRejectedValueOnce(slackError("not_in_channel"));
    await expect(notifyEvents(group, NOW)).rejects.toThrow();

    putCalendar({});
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
    putCalendar({ today: [sportsDay] });

    await groups.doc(GROUP_ID).set({
      name: "Test Group",
      events_calendar_id: "calendar_events",
      slack_event_channel_id: "channel_events",
    });
    await groups.doc(OTHER_GROUP_ID).set({
      name: "Other Group",
      events_calendar_id: "calendar_other",
      slack_event_channel_id: "channel_other",
    });
  });

  afterEach(async () => {
    for (const id of [GROUP_ID, OTHER_GROUP_ID]) {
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
