import { describe, expect, it } from "vitest";

import {
  EmptyRecurrenceError,
  OffRecurrenceError,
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

  it("時刻だけを変えると、取りやめた回と、その回だけの名前が残ること", () => {
    const edited = cancelOn(
      changeOn(weekly, "2027-01-13", {
        ...instanceOn(weekly, "2027-01-13")!,
        title: "特別朝礼",
      }),
      "2027-01-06",
    );

    const { series } = changeAll(edited, "2027-01-20", {
      ...edit("2027-01-20"),
      start: at("2027-01-20", "09:00"),
      end: at("2027-01-20", "09:30"),
    });

    expect(summaryOf(series)).toEqual([
      undefined,
      ["特別朝礼", at("2027-01-13", "09:00")],
      ["テスト朝礼", at("2027-01-20", "09:00")],
      ["テスト朝礼", at("2027-01-27", "09:00")],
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
});

describe("changeAll で繰り返しを変えたとき", () => {
  const recurring = (series: EventSeries, date: string, change: object) => ({
    ...instanceOn(series, date)!,
    recurrence: series.recurrence,
    ...change,
  });
  const datesOf = (series: EventSeries) =>
    seriesDates(series, "2026-01-01", "2028-12-31").filter((date) =>
      instanceOn(series, date),
    );

  it("その回だけ変えた名前と日時を、変えていなければほかの回に広げないこと", () => {
    const special = changeOn(weekly, "2027-01-13", {
      ...weekly,
      title: "特別朝礼",
      start: at("2027-01-13", "13:00"),
      end: at("2027-01-13", "14:00"),
    });

    const { series } = changeAll(
      special,
      "2027-01-13",
      recurring(special, "2027-01-13", { location: "講堂" }),
    );

    expect(instanceOn(series, "2027-01-13")).toEqual(
      expect.objectContaining({ title: "特別朝礼", location: "講堂" }),
    );
    expect(instanceOn(series, "2027-01-20")).toEqual({
      title: "テスト朝礼",
      location: "講堂",
      start: at("2027-01-20", "10:00"),
      end: at("2027-01-20", "11:00"),
    });
  });

  const series = (start: string, recurrence: string): EventSeries => ({
    title: "テスト集会",
    start: at(start, "10:00"),
    end: at(start, "11:00"),
    recurrence: `RRULE:${recurrence}`,
  });

  // 2027年1月6日は水曜、7月21日は第3水曜
  it.each([
    [
      "毎週水曜を木曜に",
      series("2027-01-06", "FREQ=WEEKLY;BYDAY=WE"),
      { from: "2027-01-13", to: "2027-01-14" },
      "FREQ=WEEKLY;BYDAY=TH;UNTIL=20270122",
      ["2027-01-07", "2027-01-14", "2027-01-21"],
    ],
    [
      "毎週水曜を月曜に",
      series("2027-01-06", "FREQ=WEEKLY;BYDAY=WE"),
      { from: "2027-01-13", to: "2027-01-11" },
      "FREQ=WEEKLY;BYDAY=MO;UNTIL=20270115",
      ["2027-01-04", "2027-01-11"],
    ],
    [
      "第3水曜を第3木曜に",
      series("2027-07-21", "FREQ=MONTHLY;BYDAY=3WE"),
      { from: "2027-08-18", to: "2027-08-19" },
      "FREQ=MONTHLY;BYDAY=3TH;UNTIL=20270920",
      ["2027-07-15", "2027-08-19", "2027-09-16"],
    ],
    [
      "日の指定のない毎月10日を30日に",
      series("2027-02-10", "FREQ=MONTHLY;BYMONTHDAY=10"),
      { from: "2027-03-10", to: "2027-03-30" },
      "FREQ=MONTHLY;UNTIL=20270430",
      ["2027-03-30", "2027-04-30"],
    ],
    [
      "2か月ごとの10日を30日に",
      series("2027-02-10", "FREQ=MONTHLY;INTERVAL=2;BYMONTHDAY=10"),
      { from: "2027-04-10", to: "2027-04-30" },
      "FREQ=MONTHLY;INTERVAL=2;BYMONTHDAY=30;UNTIL=20270630",
      ["2027-04-30", "2027-06-30"],
    ],
    [
      "隔週の月曜と金曜を金曜だけに",
      series("2027-01-08", "FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,FR"),
      { from: "2027-01-18", to: "2027-01-18" },
      "FREQ=WEEKLY;INTERVAL=2;BYDAY=FR;UNTIL=20270205",
      ["2027-01-08", "2027-01-22", "2027-02-05"],
    ],
    [
      "週の途中から始まる月曜と水曜を、水曜と金曜に",
      series("2027-01-06", "FREQ=WEEKLY;BYDAY=MO,WE"),
      { from: "2027-01-11", to: "2027-01-15" },
      "FREQ=WEEKLY;BYDAY=WE,FR;UNTIL=20270115",
      ["2027-01-06", "2027-01-08", "2027-01-13", "2027-01-15"],
    ],
    [
      "最初の回を翌週に",
      series("2027-01-06", "FREQ=WEEKLY;BYDAY=WE"),
      { from: "2027-01-06", to: "2027-01-13" },
      "FREQ=WEEKLY;BYDAY=WE;UNTIL=20270120",
      ["2027-01-13", "2027-01-20"],
    ],
  ])("%s変えられること", (_, before, { from, to }, recurrence, expected) => {
    const changed = changeAll(before, from, {
      ...before,
      start: at(to, "10:00"),
      end: at(to, "11:00"),
      recurrence: `RRULE:${recurrence}`,
    });

    expect(datesOf(changed.series)).toEqual(expected);
  });

  it("その回だけの日時・名前と取りやめは残さず、その回だけの時刻も広げないこと", () => {
    const moved = cancelOn(
      changeOn(weekly, "2027-01-13", {
        ...weekly,
        start: at("2027-01-20", "13:00"),
        end: at("2027-01-20", "14:00"),
      }),
      "2027-01-27",
    );

    const { series: changed, date } = changeAll(
      moved,
      "2027-01-13",
      recurring(moved, "2027-01-13", {
        start: at("2027-01-21", "13:00"),
        end: at("2027-01-21", "14:00"),
        recurrence: "RRULE:FREQ=WEEKLY;BYDAY=TH;UNTIL=20270128",
      }),
    );

    expect(date).toBe("2027-01-21");
    expect(summaryOf(changed)).toEqual([
      ["テスト朝礼", at("2027-01-07", "10:00")],
      ["テスト朝礼", at("2027-01-14", "10:00")],
      ["テスト朝礼", at("2027-01-21", "10:00")],
      ["テスト朝礼", at("2027-01-28", "10:00")],
    ]);
  });

  it("繰り返しを変えずに最初の回の日を戻しても、ほかの回の取りやめが残ること", () => {
    const moved = cancelOn(
      changeOn(weekly, "2027-01-06", {
        ...weekly,
        start: at("2027-01-07", "10:00"),
        end: at("2027-01-07", "11:00"),
      }),
      "2027-01-20",
    );

    const { series: changed } = changeAll(
      moved,
      "2027-01-06",
      recurring(moved, "2027-01-06", { start: weekly.start, end: weekly.end }),
    );

    expect(datesOf(changed)).toEqual([
      "2027-01-06",
      "2027-01-13",
      "2027-01-27",
    ]);
  });

  it("動かした先の日が繰り返しに当たらなければ throw すること", () => {
    expect(() =>
      changeAll(
        weekly,
        "2027-01-13",
        recurring(weekly, "2027-01-13", {
          start: at("2027-01-14", "10:00"),
          end: at("2027-01-14", "11:00"),
        }),
      ),
    ).toThrow(OffRecurrenceError);
  });

  it("変えた回が無くなれば、取りやめていない最初の回を返すこと", () => {
    const { date, instance } = changeAll(
      cancelOn(weekly, "2027-01-06"),
      "2027-01-20",
      recurring(weekly, "2027-01-20", {
        recurrence: "RRULE:FREQ=WEEKLY;BYDAY=WE;UNTIL=20270119",
      }),
    );

    expect(date).toBe("2027-01-13");
    expect(instance.start).toEqual(at("2027-01-13", "10:00"));
  });

  it("取りやめた回しか残らなければ throw すること", () => {
    expect(() =>
      changeAll(
        cancelOn(weekly, "2027-01-06"),
        "2027-01-20",
        recurring(weekly, "2027-01-20", {
          recurrence: "RRULE:FREQ=WEEKLY;BYDAY=WE;UNTIL=20270112",
        }),
      ),
    ).toThrow(EmptyRecurrenceError);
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
