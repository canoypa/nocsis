import type { Migration } from "../../../../src/services/migration_service.js";

// 前のマイグレーションの後に流れることを確かめる。前のものが書いた後なら、title は残っていない
export const migrate: Migration = async ({ firestore }) => {
  const items = await firestore.collection("migration_test_items").get();
  return {
    with_title: items.docs.filter((doc) => doc.get("title") !== undefined)
      .length,
  };
};
