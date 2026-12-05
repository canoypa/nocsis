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
      "Slack の ID を前の置き場に持つ生徒",
      {
        group_id: "g1",
        role: "student",
        stuNo: 2,
        name: "生徒 二郎",
        slackUserId: "",
      },
    ],
    [
      "抜けた生徒",
      { group_id: "g1", role: "student", left_date: "2026-12-01" },
    ],
    [
      "Slack の ID を古い置き場に持つ先生",
      { group_id: "g1", role: "teacher", name: "先生", slackUserId: "U1" },
    ],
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
    ["名前のない先生", { group_id: "g1", role: "teacher", slackUserId: "U1" }],
  ])("%s は定義に合わない", (_, data) => {
    expect(parse(data).success).toBe(false);
  });
});
