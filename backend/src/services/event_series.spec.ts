import { describe, expect, it } from "vitest";

import {
  type EventSeries,
  cancelOn,
  changeAll,
  changeOn,
  endOfSeries,
  instanceOn,
  isEmpty,
  seriesDates,
  splitAt,
} from "./event_series.js";

const at = (date: string, time: string) => ({
  dateTime: `${date}T${time}:00+09:00`,
});

/** 2027年1月6日 (水) から毎週水曜の 10:00–11:00。最後は1月27日 */
const weekly: EventSeries = {
  title: "テスト朝礼",
  location: "体育館",
  start: at("2027-01-06", "10:00"),
  end: at("2027-01-06", "11:00"),
  recurrence: "RRULE:FREQ=WEEKLY;BYDAY=WE;UNTIL=20270127",
};

const summaryOf = (series: EventSeries) =>
  seriesDates(series, "2026-01-01", "2028-12-31").map((date) => {
    const instance = instanceOn(series, date);
    return instance && [instance.title, instance.start];
  });

describe("instanceOn", () => {
  it("その回の日に動かした中身を返すこと", () => {
    expect(instanceOn(weekly, "2027-01-20")).toEqual({
      title: "テスト朝礼",
      location: "体育館",
      start: at("2027-01-20", "10:00"),
      end: at("2027-01-20", "11:00"),
    });
  });

  it("繰り返しに当たらない日と、取りやめた回は undefined を返すこと", () => {
    const cancelled = cancelOn(weekly, "2027-01-13");

    expect(instanceOn(weekly, "2027-01-14")).toBeUndefined();
    expect(instanceOn(cancelled, "2027-01-13")).toBeUndefined();
  });

  it("日をまたぐ回は、終わりも同じ日数だけ動かすこと", () => {
    const camp: EventSeries = {
      title: "テスト合宿",
      start: { date: "2027-01-30" },
      end: { date: "2027-02-02" },
      recurrence: "RRULE:FREQ=MONTHLY;BYDAY=-1SA",
    };

    expect(instanceOn(camp, "2027-02-27")).toEqual({
      title: "テスト合宿",
      start: { date: "2027-02-27" },
      end: { date: "2027-03-02" },
    });
  });
});

describe("changeAll", () => {
  const edit = (date: string) => ({
    ...instanceOn(weekly, date)!,
    recurrence: weekly.recurrence,
  });

  it("途中の回で名前だけ変えても、最初の回から変え、日時を動かさないこと", () => {
    const { series, date } = changeAll(weekly, "2027-01-20", {
      ...edit("2027-01-20"),
      title: "テスト集会",
    });

    expect(date).toBe("2027-01-20");
    expect(summaryOf(series)).toEqual([
      ["テスト集会", at("2027-01-06", "10:00")],
      ["テスト集会", at("2027-01-13", "10:00")],
      ["テスト集会", at("2027-01-20", "10:00")],
      ["テスト集会", at("2027-01-27", "10:00")],
    ]);
  });

  it("日と曜日を動かすと、ほかの回と、その回だけの変更も同じ日数だけ動くこと", () => {
    const edited = cancelOn(
      changeOn(weekly, "2027-01-13", {
        ...instanceOn(weekly, "2027-01-13")!,
        title: "特別朝礼",
      }),
      "2027-01-06",
    );

    const { series, date } = changeAll(edited, "2027-01-20", {
      ...edit("2027-01-20"),
      start: at("2027-01-21", "09:00"),
      end: at("2027-01-21", "09:30"),
      recurrence: "RRULE:FREQ=WEEKLY;BYDAY=TH;UNTIL=20270128",
    });

    expect(date).toBe("2027-01-21");
    expect(summaryOf(series)).toEqual([
      undefined,
      ["特別朝礼", at("2027-01-14", "09:00")],
      ["テスト朝礼", at("2027-01-21", "09:00")],
      ["テスト朝礼", at("2027-01-28", "09:00")],
    ]);
  });

  it("その回だけ動かした回で名前を変えても、その回の日時はほかの回に移らないこと", () => {
    const moved = {
      ...instanceOn(weekly, "2027-01-27")!,
      start: at("2027-01-28", "15:00"),
      end: at("2027-01-28", "16:00"),
    };

    const { series } = changeAll(
      changeOn(weekly, "2027-01-27", moved),
      "2027-01-27",
      { ...moved, title: "テスト集会", recurrence: weekly.recurrence },
    );

    expect(summaryOf(series)).toEqual([
      ["テスト集会", at("2027-01-06", "10:00")],
      ["テスト集会", at("2027-01-13", "10:00")],
      ["テスト集会", at("2027-01-20", "10:00")],
      ["テスト集会", at("2027-01-28", "15:00")],
    ]);
  });

  it("新しい繰り返しに当たらなくなった回の変更を残さないこと", () => {
    const { series, date } = changeAll(
      cancelOn(weekly, "2027-01-13"),
      "2027-01-20",
      { ...edit("2027-01-20"), recurrence: "RRULE:FREQ=MONTHLY;BYDAY=1WE" },
    );

    expect(series.overrides).toBeUndefined();
    expect(date).toBe("2027-01-06");
  });
});

describe("splitAt", () => {
  it("その回の前までと、その回からに分け、回ごとの変更もそれぞれに残すこと", () => {
    const edited = cancelOn(cancelOn(weekly, "2027-01-06"), "2027-01-27");

    const { before, after } = splitAt(edited, "2027-01-20");

    expect(summaryOf(before!)).toEqual([
      undefined,
      ["テスト朝礼", at("2027-01-13", "10:00")],
    ]);
    expect(summaryOf(after)).toEqual([
      ["テスト朝礼", at("2027-01-20", "10:00")],
      undefined,
    ]);
  });

  it("最初の回で分けると、前は無いこと", () => {
    expect(splitAt(weekly, "2027-01-06")).toEqual({ after: weekly });
  });
});

describe("isEmpty", () => {
  it("すべての回を取りやめたときだけ true を返すこと", () => {
    const dates = ["2027-01-06", "2027-01-13", "2027-01-20", "2027-01-27"];

    expect(isEmpty(dates.slice(1).reduce(cancelOn, weekly))).toBe(false);
    expect(isEmpty(dates.reduce(cancelOn, weekly))).toBe(true);
  });
});

describe("endOfSeries", () => {
  it("最後の回と、後ろへ動かした回のうち、遅い方の終わりより前にならないこと", () => {
    const moved = changeOn(weekly, "2027-01-27", {
      ...weekly,
      start: at("2027-02-10", "10:00"),
      end: at("2027-02-10", "11:00"),
    });

    expect(endOfSeries(weekly)).toEqual(new Date("2027-01-27T11:00:00+09:00"));
    expect(endOfSeries(moved)).toEqual(new Date("2027-02-10T11:00:00+09:00"));
  });

  it("終わりのない繰り返しは undefined を返すこと", () => {
    expect(
      endOfSeries({ ...weekly, recurrence: "RRULE:FREQ=WEEKLY;BYDAY=WE" }),
    ).toBeUndefined();
  });
});
