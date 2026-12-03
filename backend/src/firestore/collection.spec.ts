import { Timestamp } from "firebase-admin/firestore";
import { afterEach, describe, expect, it } from "vitest";

import { firestore } from "../clients/firebase.js";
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

  describe("読むとき", () => {
    const ref = () =>
      collection(schema.displays, { groupId: "collection_spec" }).doc("d1");

    afterEach(async () => {
      await firestore.doc("groups/collection_spec/displays/d1").delete();
    });

    it("定義どおりのドキュメントは、そのまま読める", async () => {
      const created_at = Timestamp.fromMillis(0);
      await firestore
        .doc("groups/collection_spec/displays/d1")
        .set({ name: "ディスプレイ 1", created_at });

      expect((await ref().get()).data()).toEqual({
        name: "ディスプレイ 1",
        created_at,
      });
    });

    it("定義にない項目も、消さずに読む", async () => {
      const created_at = Timestamp.fromMillis(0);
      await firestore
        .doc("groups/collection_spec/displays/d1")
        .set({ name: "ディスプレイ 1", created_at, extra: 1 });

      expect((await ref().get()).data()).toEqual({
        name: "ディスプレイ 1",
        created_at,
        extra: 1,
      });
    });

    it("定義と合わないドキュメントは、読むと失敗する", async () => {
      await firestore
        .doc("groups/collection_spec/displays/d1")
        .set({ name: "ディスプレイ 1" });

      const snapshot = await ref().get();

      expect(() => snapshot.data()).toThrow(
        "groups/collection_spec/displays/d1 が定義と合いません",
      );
    });
  });
});
