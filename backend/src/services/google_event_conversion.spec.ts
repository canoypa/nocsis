import type { calendar_v3 as CalendarV3 } from "@googleapis/calendar";
import { describe, expect, it } from "vitest";

import { type EventSeries, instanceOn, seriesDates } from "./event_series.js";
import { convertGoogleEvents } from "./google_event_conversion.js";

const at = (date: string, time: string) => ({
  dateTime: `${date}T${time}:00+09:00`,
});

const single: CalendarV3.Schema$Event = {
  id: "single",
  status: "confirmed",
  summary: "テスト保護者会",
  start: at("2027-01-06", "10:00"),
  end: at("2027-01-06", "11:00"),
};

/** 2027年1月6日 (水) からの繰り返し */
const recurring = (...recurrence: string[]): CalendarV3.Schema$Event => ({
  ...single,
  id: "series",
  start: { ...single.start, timeZone: "Asia/Tokyo" },
  recurrence,
});

const exception = (
  date: string,
  change: CalendarV3.Schema$Event,
): CalendarV3.Schema$Event => ({
  ...single,
  id: `series_${date}`,
  recurringEventId: "series",
  originalStartTime: at(date, "10:00"),
  ...change,
});

const datesOf = (items: CalendarV3.Schema$Event[]) => {
  const series = convertGoogleEvents(items).converted[0].event as EventSeries;
  return seriesDates(series, "2026-01-01", "2028-12-31").filter((date) =>
    instanceOn(series, date),
  );
};

describe("convertGoogleEvents", () => {
  it("時刻のあるイベントを、日本時間にそろえて変えること", () => {
    const { converted } = convertGoogleEvents([
      {
        ...single,
        location: "体育館",
        description: "<b>countdown</b>",
        start: { dateTime: "2027-01-06T01:00:00Z" },
      },
    ]);

    expect(converted).toEqual([
      {
        id: "single",
        event: {
          title: "テスト保護者会",
          location: "体育館",
          description: "<b>countdown</b>",
          start: at("2027-01-06", "10:00"),
          end: at("2027-01-06", "11:00"),
        },
      },
    ]);
  });

  it("終日のイベントと、名前のないイベントを変えること", () => {
    const { converted } = convertGoogleEvents([
      {
        id: "allday",
        start: { date: "2027-01-09" },
        end: { date: "2027-01-11" },
      },
    ]);

    expect(converted[0].event).toEqual({
      title: "（タイトルなし）",
      start: { date: "2027-01-09" },
      end: { date: "2027-01-11" },
    });
  });

  it.each([
    [
      "回数",
      ["RRULE:FREQ=WEEKLY;COUNT=3"],
      ["2027-01-06", "2027-01-13", "2027-01-20"],
    ],
    [
      "最後の日の終わりまでの日時",
      ["RRULE:FREQ=WEEKLY;BYDAY=WE;UNTIL=20270113T145959Z"],
      ["2027-01-06", "2027-01-13"],
    ],
    [
      "最後の日の、回の始まりより前の日時",
      ["RRULE:FREQ=WEEKLY;BYDAY=WE;UNTIL=20270113T000000Z"],
      ["2027-01-06"],
    ],
    [
      "除いた日",
      [
        "EXDATE;TZID=Asia/Tokyo:20270106T100000,20270120T100000",
        "RRULE:FREQ=WEEKLY;BYDAY=WE;UNTIL=20270127",
      ],
      ["2027-01-13", "2027-01-27"],
    ],
  ])("%sのある繰り返しで、同じ日に回があること", (_, recurrence, expected) => {
    expect(datesOf([recurring(...recurrence)])).toEqual(expected);
  });

  it("その回だけの取りやめと変更を、並びによらず引き継ぐこと", () => {
    const { converted } = convertGoogleEvents([
      exception("2027-01-13", { status: "cancelled" }),
      exception("2027-01-20", {
        summary: "特別保護者会",
        start: at("2027-01-21", "13:00"),
        end: at("2027-01-21", "14:00"),
      }),
      recurring("RRULE:FREQ=WEEKLY;BYDAY=WE"),
    ]);

    expect(converted).toHaveLength(1);
    const series = converted[0].event as EventSeries;
    expect(instanceOn(series, "2027-01-13")).toBeUndefined();
    expect(instanceOn(series, "2027-01-20")).toEqual({
      title: "特別保護者会",
      start: at("2027-01-21", "13:00"),
      end: at("2027-01-21", "14:00"),
    });
  });

  it("繰り返しに当たらなくなった回は、1回のイベントとして残すこと", () => {
    const { converted } = convertGoogleEvents([
      recurring("RRULE:FREQ=WEEKLY;BYDAY=WE;UNTIL=20270106"),
      exception("2027-01-20", { summary: "残った回" }),
      exception("2027-01-27", { status: "cancelled" }),
    ]);

    expect(converted.map(({ event }) => event.title)).toEqual([
      "テスト保護者会",
      "残った回",
    ]);
  });

  it("同じ日でも時刻の違う回の取りやめと変更を、今の回に当てないこと", () => {
    const at13 = { ...at("2027-01-06", "13:00"), timeZone: "Asia/Tokyo" };
    const items = [
      {
        ...recurring(
          "RRULE:FREQ=WEEKLY;BYDAY=WE;UNTIL=20270127",
          "EXDATE;TZID=Asia/Tokyo:20270127T100000",
        ),
        start: at13,
        end: at("2027-01-06", "14:00"),
      },
      exception("2027-01-13", { status: "cancelled" }),
      exception("2027-01-20", { summary: "残った回" }),
    ];

    expect(datesOf(items)).toEqual([
      "2027-01-06",
      "2027-01-13",
      "2027-01-20",
      "2027-01-27",
    ]);
    expect(convertGoogleEvents(items).converted[1].event.title).toBe(
      "残った回",
    );
  });

  it("ほかの時差で書いた、除いた日を引き継ぐこと", () => {
    expect(
      datesOf([
        recurring(
          "RRULE:FREQ=WEEKLY;BYDAY=WE;UNTIL=20270120",
          "EXDATE;TZID=UTC:20270113T010000",
        ),
      ]),
    ).toEqual(["2027-01-06", "2027-01-20"]);
  });

  it("終わりが始まりと同じ日の終日のイベントを、1日のイベントにすること", () => {
    const { converted } = convertGoogleEvents([
      {
        id: "allday",
        summary: "文化祭",
        start: { date: "2027-01-09" },
        end: { date: "2027-01-09" },
      },
    ]);

    expect(converted[0].event.end).toEqual({ date: "2027-01-10" });
  });

  it("すべての回を取りやめたイベントを取り込まないこと", () => {
    expect(
      convertGoogleEvents([
        recurring("RRULE:FREQ=WEEKLY;COUNT=2"),
        exception("2027-01-06", { status: "cancelled" }),
        exception("2027-01-13", { status: "cancelled" }),
      ]).converted,
    ).toEqual([]);
  });

  it("消したイベントを取り込まないこと", () => {
    expect(convertGoogleEvents([{ id: "gone", status: "cancelled" }])).toEqual({
      converted: [],
      unsupported: [],
    });
  });

  it.each([
    ["日を足した繰り返し", recurring("RRULE:FREQ=DAILY", "RDATE:20270301")],
    ["時間単位の繰り返し", recurring("RRULE:FREQ=HOURLY")],
    ["最初の日が当たらない繰り返し", recurring("RRULE:FREQ=WEEKLY;BYDAY=FR")],
    [
      "始まりより前に終わるイベント",
      { ...recurring("RRULE:FREQ=DAILY"), end: at("2027-01-05", "10:00") },
    ],
    [
      "夏時間のある地域の繰り返し",
      {
        ...recurring("RRULE:FREQ=DAILY"),
        start: { ...single.start, timeZone: "America/New_York" },
      },
    ],
  ])("%sは、理由をつけて知らせること", (_, item) => {
    const { converted, unsupported } = convertGoogleEvents([
      item,
      single,
      exception("2027-01-13", { summary: "特別保護者会" }),
    ]);

    expect(converted.map(({ id }) => id)).toEqual(["single"]);
    expect(unsupported).toEqual([
      {
        id: "series",
        title: "テスト保護者会",
        reason: expect.any(String),
      },
      {
        id: "series_2027-01-13",
        title: "特別保護者会",
        reason: "元の繰り返しを取り込めない",
      },
    ]);
  });
});
