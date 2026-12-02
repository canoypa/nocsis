import { describe, expect, it } from "vitest";

import { type CollectionDef, collection } from "./collection.js";
import * as schema from "./schema.js";

describe("collection", () => {
  it("トップレベルのコレクションは、定義のパスをそのまま使う", () => {
    expect(collection(schema.role_bindings).path).toBe("role_bindings");
  });

  it("パスの {名前} を、親のドキュメントの ID で埋める", () => {
    expect(collection(schema.displays, { groupId: "g1" }).path).toBe(
      "groups/g1/displays",
    );
  });

  it("親のドキュメントの ID がなければ、参照を作らない", () => {
    const def: CollectionDef = schema.displays;

    expect(() => collection(def, {})).toThrow(/groupId/);
  });
});
