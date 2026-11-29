import type { Migration } from "../../../../src/services/migration_service.js";

export const migrate: Migration = async ({ firestore }) => {
  const items = await firestore.collection("migration_test_items").get();
  return {
    with_title: items.docs.filter((doc) => doc.get("title") !== undefined)
      .length,
  };
};
