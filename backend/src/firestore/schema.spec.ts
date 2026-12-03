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
