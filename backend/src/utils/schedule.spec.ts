import { describe, expect, it } from "vitest";

import { datesOf, isExpandable, runLengthsOf } from "./schedule.js";

const sorted = (dates: Set<string>) => [...dates].toSorted();

describe("datesOf", () => {
  it("繰り返さない予定は、始まりの日から終わりの日の前日までに当たること", () => {
    const dates = datesOf(
      { start: { date: "2026-12-24" }, end: { date: "2026-12-27" } },
      "2026-12-20",
      "2026-12-31",
    );

    expect(sorted(dates)).toEqual(["2026-12-24", "2026-12-25", "2026-12-26"]);
  });

  it("範囲の外の日は返さないこと", () => {
    const dates = datesOf(
      { start: { date: "2026-12-24" }, end: { date: "2027-01-08" } },
      "2027-01-06",
      "2027-01-10",
    );

    expect(sorted(dates)).toEqual(["2027-01-06", "2027-01-07"]);
  });

  it("開始日のない毎週の繰り返しは、どの週の曜日にも当たること", () => {
    // 2026-12-12 は土曜
    const dates = datesOf(
      { recurrence: "RRULE:FREQ=WEEKLY;BYDAY=SA,SU" },
      "2026-12-11",
      "2026-12-21",
    );

    expect(sorted(dates)).toEqual([
      "2026-12-12",
      "2026-12-13",
      "2026-12-19",
      "2026-12-20",
    ]);
  });

  it("毎月第3水曜の繰り返しに当たること", () => {
    const dates = datesOf(
      { recurrence: "RRULE:FREQ=MONTHLY;BYDAY=3WE" },
      "2026-12-01",
      "2027-02-28",
    );

    expect(sorted(dates)).toEqual(["2026-12-16", "2027-01-20", "2027-02-17"]);
  });

  it("開始日のある繰り返しは、開始日より前に当たらないこと", () => {
    const dates = datesOf(
      {
        start: { date: "2026-12-14" },
        end: { date: "2026-12-15" },
        recurrence: "RRULE:FREQ=WEEKLY;BYDAY=MO",
      },
      "2026-12-01",
      "2026-12-31",
    );

    expect(sorted(dates)).toEqual(["2026-12-14", "2026-12-21", "2026-12-28"]);
  });

  it("UNTIL の日まで当たり、その後は当たらないこと", () => {
    const dates = datesOf(
      { recurrence: "RRULE:FREQ=WEEKLY;BYDAY=FR;UNTIL=20261218" },
      "2026-12-01",
      "2026-12-31",
    );

    expect(sorted(dates)).toEqual(["2026-12-04", "2026-12-11", "2026-12-18"]);
  });

  it("2日以上の回は、範囲の前に始まった回も範囲の中の日に当たること", () => {
    // 毎週土曜から2日間
    const dates = datesOf(
      {
        start: { date: "2026-12-05" },
        end: { date: "2026-12-07" },
        recurrence: "RRULE:FREQ=WEEKLY",
      },
      "2026-12-13",
      "2026-12-19",
    );

    expect(sorted(dates)).toEqual(["2026-12-13", "2026-12-19"]);
  });
});

describe("runLengthsOf", () => {
  it("予定に当たる日に、範囲の外も含めて続く日数が付くこと", () => {
    const summer = {
      start: { date: "2026-08-01" },
      end: { date: "2026-09-01" },
    };

    expect(runLengthsOf(summer, "2026-08-30", "2026-09-02")).toEqual(
      new Map([
        ["2026-08-30", 31],
        ["2026-08-31", 31],
      ]),
    );
  });

  it("毎週の土日は2日ずつ続くこと", () => {
    // 2026-12-12 は土曜
    expect(
      runLengthsOf(
        { recurrence: "RRULE:FREQ=WEEKLY;BYDAY=SA,SU" },
        "2026-12-11",
        "2026-12-19",
      ),
    ).toEqual(
      new Map([
        ["2026-12-12", 2],
        ["2026-12-13", 2],
        ["2026-12-19", 2],
      ]),
    );
  });

  it("すべての曜日を選んだ毎週の繰り返しは、1日の予定でも続けて数えること", () => {
    const lengths = runLengthsOf(
      { recurrence: "RRULE:FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR,SA,SU" },
      "2026-12-11",
      "2026-12-11",
    );

    expect(lengths.get("2026-12-11")).toBeGreaterThan(7);
  });
});

describe("isExpandable", () => {
  const day = (date: string) => ({ date });

  it.each([
    ["毎日", { recurrence: "RRULE:FREQ=DAILY" }],
    ["毎週の曜日", { recurrence: "RRULE:FREQ=WEEKLY;BYDAY=SA,SU" }],
    ["毎月の第◯曜日", { recurrence: "RRULE:FREQ=MONTHLY;BYDAY=3WE" }],
    ["毎月の日", { recurrence: "RRULE:FREQ=MONTHLY;BYMONTHDAY=1" }],
    [
      "毎年の月と日",
      { recurrence: "RRULE:FREQ=YEARLY;BYMONTH=5;BYMONTHDAY=3" },
    ],
  ])("開始日のない%sは展開できること", (_, schedule) => {
    expect(isExpandable(schedule)).toBe(true);
  });

  it.each([
    ["回数", "RRULE:FREQ=WEEKLY;BYDAY=MO;COUNT=5"],
    ["間隔", "RRULE:FREQ=WEEKLY;INTERVAL=2;BYDAY=MO"],
    ["曜日のない毎週", "RRULE:FREQ=WEEKLY"],
    ["日のない毎月", "RRULE:FREQ=MONTHLY"],
    ["月のない毎年", "RRULE:FREQ=YEARLY;BYMONTHDAY=3"],
  ])(
    "開始日のない繰り返しは、%sで開始日によって当たる日が変わるので展開できないこと",
    (_, recurrence) => {
      expect(isExpandable({ recurrence })).toBe(false);
    },
  );

  it("開始日のある繰り返しは、間隔や回数があっても展開できること", () => {
    expect(
      isExpandable({
        start: day("2026-12-07"),
        end: day("2026-12-08"),
        recurrence: "RRULE:FREQ=WEEKLY;INTERVAL=2;COUNT=5",
      }),
    ).toBe(true);
  });

  it("開始日が繰り返しの最初の回にならないものは展開できないこと", () => {
    // 2026-12-16 は水曜
    expect(
      isExpandable({
        start: day("2026-12-16"),
        end: day("2026-12-17"),
        recurrence: "RRULE:FREQ=WEEKLY;BYDAY=SA",
      }),
    ).toBe(false);
  });

  it.each([
    ["分単位の繰り返し", "RRULE:FREQ=MINUTELY"],
    ["読めない曜日", "RRULE:FREQ=WEEKLY;BYDAY=XX"],
  ])("%sは展開できないこと", (_, recurrence) => {
    expect(isExpandable({ recurrence })).toBe(false);
  });
});
