import { describe, expect, it } from "vitest";

import { datesOf } from "./all_day_schedule.js";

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

  it("開始日が繰り返しに合わなくても、開始日には当たらないこと", () => {
    // 2026-12-16 は水曜
    const dates = datesOf(
      {
        start: { date: "2026-12-16" },
        end: { date: "2026-12-17" },
        recurrence: "RRULE:FREQ=WEEKLY;BYDAY=SA",
      },
      "2026-12-14",
      "2026-12-20",
    );

    expect(sorted(dates)).toEqual(["2026-12-19"]);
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
