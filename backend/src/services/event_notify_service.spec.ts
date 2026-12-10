import { DateTime } from "luxon";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { firestore } from "../clients/firebase.js";
import { notifyAllEvents, notifyEvents } from "./event_notify_service.js";
import { fetchGoogleCalendarEvents } from "./google_calendar_service.js";
import { fetchSecret } from "./secret_manager_service.js";

const { postMessage } = vi.hoisted(() => ({ postMessage: vi.fn() }));

// Slack・Secret Manager・Google カレンダーは外のサービス。Secret Manager を msw で返すと
// Firestore エミュレータ (gRPC) が止まるので、ここでは結果だけを差し替える
vi.mock("@slack/web-api", () => ({
  WebClient: class {
    chat: { postMessage: (args: unknown) => unknown };
    constructor(token: string) {
      this.chat = { postMessage: (args) => postMessage(token, args) };
    }
  },
}));
vi.mock("./secret_manager_service.js", () => ({ fetchSecret: vi.fn() }));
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

const NOT_FOUND = Object.assign(new Error("not found"), { code: 5 });

describe("行事の通知", () => {
  beforeEach(() => {
    vi.mocked(fetchSecret).mockImplementation(async (name) => `token:${name}`);
    postMessage.mockResolvedValue({ ok: true });
  });

  afterEach(async () => {
    await notification.delete();
  });

  it("今日の行事とカウントダウン中の行事を、グループのチャンネルに1通で知らせること", async () => {
    putCalendar({ today: [sportsDay], countdown: [graduation] });

    await notifyEvents(group, NOW);

    expect(postMessage).toHaveBeenCalledTimes(1);
    const [token, message] = postMessage.mock.calls[0];
    expect(token).toBe(`token:group_${GROUP_ID}-slack_token`);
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
});

describe("すべてのグループへの行事の通知", () => {
  const groups = firestore.collection("groups");

  beforeEach(async () => {
    vi.mocked(fetchSecret).mockImplementation(async (name) => `token:${name}`);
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
    vi.mocked(fetchSecret).mockImplementation(async (name) => {
      if (name === `group_${OTHER_GROUP_ID}-slack_token`) throw NOT_FOUND;
      return `token:${name}`;
    });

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
