import { Timestamp } from "firebase-admin/firestore";
import { describe, expect, it } from "vitest";
import { z } from "zod";

import { type CollectionDef, fieldMeta } from "./collection.js";
import * as schema from "./schema.js";

const fieldsOf = (type: z.ZodType, prefix = ""): [string, z.ZodType][] => {
  if (type instanceof z.ZodObject) {
    return Object.entries(type.shape as Record<string, z.ZodType>).flatMap(
      ([key, field]) => [
        [`${prefix}${key}`, field] as [string, z.ZodType],
        ...fieldsOf(field, `${prefix}${key}.`),
      ],
    );
  }
  if (type instanceof z.ZodOptional || type instanceof z.ZodNullable) {
    return fieldsOf(type.unwrap() as z.ZodType, prefix);
  }
  if (type instanceof z.ZodArray) {
    return fieldsOf(type.element as z.ZodType, `${prefix}[].`);
  }
  if (type instanceof z.ZodRecord) {
    return fieldsOf(type.valueType as z.ZodType, `${prefix}{}.`);
  }
  if (type instanceof z.ZodUnion) {
    return (type.options as z.ZodType[]).flatMap((option) =>
      fieldsOf(option, prefix),
    );
  }
  return [];
};

const definitions: CollectionDef[] = Object.values(schema);

describe("Firestore の定義", () => {
  it.each(definitions.map((def) => [def.path, def] as const))(
    "%s のすべての項目に説明がある",
    (_, def) => {
      const missing = [
        ["id", def.id] as [string, z.ZodType],
        ...fieldsOf(def.fields),
      ]
        .filter(([, field]) => !fieldMeta.has(field))
        .map(([name]) => name);

      expect(missing).toEqual([]);
    },
  );

  it("パスが重ならない", () => {
    const paths = definitions.map((def) => def.path);

    expect(new Set(paths).size).toBe(paths.length);
  });
});

describe("classmates", () => {
  const parse = (data: unknown) => schema.classmates.fields.safeParse(data);

  it.each([
    [
      "今いる生徒",
      {
        group_id: "g1",
        role: "student",
        stuNo: 1,
        name: "生徒 一郎",
        joined_date: "2026-04-01",
      },
    ],
    [
      "抜けた生徒",
      { group_id: "g1", role: "student", left_date: "2026-12-01" },
    ],
    ["先生", { group_id: "g1", role: "teacher", name: "先生" }],
  ])("%s を読める", (_, data) => {
    expect(parse(data).success).toBe(true);
  });

  it.each([
    [
      "出席番号のない今いる生徒",
      { group_id: "g1", role: "student", name: "生徒" },
    ],
    ["名前のない今いる生徒", { group_id: "g1", role: "student", stuNo: 1 }],
    [
      "出席番号が 0 の生徒",
      { group_id: "g1", role: "student", stuNo: 0, name: "生徒" },
    ],
    ["名前のない先生", { group_id: "g1", role: "teacher" }],
  ])("%s は定義に合わない", (_, data) => {
    expect(parse(data).success).toBe(false);
  });
});

describe("dayduty_rules", () => {
  const parse = (data: object) =>
    schema.dayduty_rules.fields.safeParse({ enabled: true, ...data });
  const day = (date: string) => ({ date });

  it.each([
    [
      "繰り返さない期間",
      {
        member: "m1",
        summary: "冬休み",
        start: day("2026-12-24"),
        end: day("2027-01-08"),
      },
    ],
    [
      "開始日のない繰り返し",
      { member: "m1", recurrence: "RRULE:FREQ=WEEKLY;BYDAY=SA,SU" },
    ],
    [
      "開始日と終わりのある繰り返し",
      {
        member: "m1",
        start: day("2026-04-15"),
        end: day("2026-04-16"),
        recurrence: "RRULE:FREQ=MONTHLY;BYDAY=3WE;UNTIL=20270317",
      },
    ],
    [
      "生徒を指さないクラス全体の決まり",
      { summary: "土日", recurrence: "RRULE:FREQ=WEEKLY;BYDAY=SA,SU" },
    ],
  ])("%s を読める", (_, data) => {
    expect(parse(data).success).toBe(true);
  });

  it.each([
    [
      "有効かどうかのない決まり",
      { recurrence: "RRULE:FREQ=DAILY", enabled: undefined },
    ],
    ["日付も繰り返しもない決まり", { member: "m1" }],
    ["終わりのない期間", { member: "m1", start: day("2026-12-24") }],
    [
      "始まりより前に終わる期間",
      { member: "m1", start: day("2026-12-24"), end: day("2026-12-24") },
    ],
    [
      "開始日だけある繰り返し",
      {
        member: "m1",
        start: day("2026-12-24"),
        recurrence: "RRULE:FREQ=WEEKLY",
      },
    ],
    ["RRULE: のない繰り返し", { member: "m1", recurrence: "FREQ=WEEKLY" }],
    [
      "読めない繰り返し",
      { member: "m1", recurrence: "RRULE:FREQ=WEEKLY;BYDAY=XX" },
    ],
    [
      "2行ある繰り返し",
      {
        member: "m1",
        recurrence: "RRULE:FREQ=DAILY\nEXDATE;VALUE=DATE:20261202",
      },
    ],
  ])("%s は定義に合わない", (_, data) => {
    expect(parse(data).success).toBe(false);
  });
});

describe("events", () => {
  const parse = (data: object) =>
    schema.events.fields.safeParse({
      title: "テスト保護者会",
      start: { dateTime: "2027-01-06T10:00:00+09:00" },
      end: { dateTime: "2027-01-06T11:00:00+09:00" },
      ends_at: Timestamp.now(),
      ...data,
    });
  const recurrence = "RRULE:FREQ=WEEKLY;BYDAY=WE;UNTIL=20270127";
  const allDay = { start: { date: "2027-01-06" }, end: { date: "2027-01-07" } };

  it.each([
    ["時刻のあるイベント", {}],
    ["終日のイベント", allDay],
    [
      "取りやめた回と変えた回のある繰り返し",
      {
        recurrence,
        overrides: [
          { date: "2027-01-13", cancelled: true },
          { date: "2027-01-20", title: "特別保護者会", ...allDay },
        ],
      },
    ],
  ])("%s を読める", (_, data) => {
    expect(parse(data).success).toBe(true);
  });

  it.each([
    ["始まりと終わりの種類が違うイベント", { end: allDay.end }],
    [
      "日本時間で書いていない日時",
      { end: { dateTime: "2027-01-06T02:00:00Z" } },
    ],
    [
      "最初の回が当たらない繰り返し",
      { recurrence: "RRULE:FREQ=WEEKLY;BYDAY=FR" },
    ],
    ["回数で終わる繰り返し", { recurrence: "RRULE:FREQ=DAILY;COUNT=3" }],
    [
      "繰り返さないのに取りやめた回のあるイベント",
      { overrides: [{ date: "2027-01-06", cancelled: true }] },
    ],
  ])("%s は定義に合わない", (_, data) => {
    expect(parse(data).success).toBe(false);
  });
});
