import { describe, expect, it } from "vitest";

import * as schema from "../schema/firestore.js";
import { collection } from "./collections.js";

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
    const def: schema.CollectionDef = schema.displays;

    expect(() => collection(def, {})).toThrow(/groupId/);
  });
});
