import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { firestore } from "../../src/clients/firebase.js";
import { fetchGoogleCalendarEvents } from "../../src/services/google_calendar_service.js";
import { weatherPoint } from "../../tests/helpers/weather_point.js";
import { run } from "./20261225_import_google_events.js";

vi.mock("../../src/services/google_calendar_service.js", () => ({
  fetchGoogleCalendarEvents: vi.fn(),
}));

const fetchEvents = vi.mocked(fetchGoogleCalendarEvents);

const clear = () => firestore.recursiveDelete(firestore.collection("groups"));

const setGroup = (id: string, calendarId: string) =>
  firestore.doc(`groups/${id}`).set({
    name: id,
    classes_calendar_id: "classes",
    events_calendar_id: calendarId,
    slack_event_channel_id: "",
    weather_point: weatherPoint,
  });

const eventsOf = (id: string) => firestore.collection(`groups/${id}/events`);
const titles = async (id: string) =>
  (await eventsOf(id).get()).docs
    .map((doc) => doc.get("title") as string)
    .toSorted();

const allDay = (id: string, summary: string) => ({
  id,
  summary,
  start: { date: "2027-01-06" },
  end: { date: "2027-01-07" },
});

beforeEach(async () => {
  await clear();
  await setGroup("g1", "calendar-1");
});
afterEach(clear);

describe("Google カレンダーからイベントを取り込む", () => {
  it("続きのページまで取り込むこと", async () => {
    fetchEvents
      .mockResolvedValueOnce({
        accessRole: "reader",
        items: [allDay("a_R1", "文化祭")],
        nextPageToken: "next",
      })
      .mockResolvedValueOnce({
        accessRole: "reader",
        items: [allDay("b", "体育祭")],
      });

    const counts = await run({ firestore, apply: true });

    expect(counts).toMatchObject({ groups: 1, matched: 2, written: 2 });
    expect(
      fetchEvents.mock.calls.map(([, { pageToken }]) => pageToken),
    ).toEqual([undefined, "next"]);
    expect(await titles("g1")).toEqual(["体育祭", "文化祭"].toSorted());
  });

  it("流し直すと今のカレンダーに合わせ、Nocsis で追加したイベントは残すこと", async () => {
    fetchEvents.mockResolvedValueOnce({
      accessRole: "reader",
      items: [allDay("a", "文化祭"), allDay("b", "体育祭")],
    });
    await run({ firestore, apply: true });
    await eventsOf("g1").doc("manual").set({ title: "手で追加" });
    fetchEvents.mockResolvedValueOnce({
      accessRole: "reader",
      items: [allDay("a", "学園祭")],
    });

    const counts = await run({ firestore, apply: true });

    expect(counts).toMatchObject({ written: 1, deleted: 1 });
    expect(await titles("g1")).toEqual(["学園祭", "手で追加"].toSorted());
  });

  it.each([
    ["読めない", () => fetchEvents.mockRejectedValueOnce(new Error("403"))],
    [
      "空き時間だけを共有している",
      () =>
        fetchEvents.mockResolvedValueOnce({
          accessRole: "freeBusyReader",
          items: [allDay("a", "")],
        }),
    ],
  ])(
    "カレンダーを%sグループの、前に取り込んだ分を変えず、ほかのグループを取り込むこと",
    async (_, failOnce) => {
      await setGroup("g2", "calendar-2");
      fetchEvents.mockResolvedValue({
        accessRole: "reader",
        items: [allDay("a", "文化祭")],
      });
      await run({ firestore, apply: true });
      failOnce();

      const counts = await run({ firestore, apply: true });

      expect(counts).toMatchObject({ groups: 1, failed: 1, deleted: 0 });
      expect(await titles("g1")).toEqual(["文化祭"]);
    },
  );

  it("定義と合わないグループがあっても、ほかのグループを取り込むこと", async () => {
    await firestore.doc("groups/g0").set({ name: "壊れたグループ" });
    fetchEvents.mockResolvedValue({
      accessRole: "reader",
      items: [allDay("a", "文化祭")],
    });

    const counts = await run({ firestore, apply: true });

    expect(counts).toMatchObject({ groups: 1, failed: 1 });
    expect(await titles("g1")).toEqual(["文化祭"]);
  });

  it("大きすぎるイベントは飛ばし、ほかを取り込むこと", async () => {
    const description = "あ".repeat(400_000);
    fetchEvents.mockResolvedValue({
      accessRole: "reader",
      items: [
        allDay("a", "文化祭"),
        { ...allDay("b", "朝礼"), recurrence: ["RRULE:FREQ=DAILY"] },
        {
          ...allDay("b_1", "特別朝礼"),
          description,
          recurringEventId: "b",
          originalStartTime: { date: "2027-01-06" },
        },
      ],
    });

    const counts = await run({ firestore, apply: true });

    expect(counts).toMatchObject({ written: 1, unsupported: 1 });
    expect(await titles("g1")).toEqual(["文化祭"]);
  });

  it("apply でなければ、数えるだけで書かないこと", async () => {
    fetchEvents.mockResolvedValue({
      accessRole: "reader",
      items: [allDay("a", "文化祭")],
    });

    const counts = await run({ firestore, apply: false });

    expect(counts).toMatchObject({ matched: 1, written: 0 });
    expect(await titles("g1")).toEqual([]);
  });
});
