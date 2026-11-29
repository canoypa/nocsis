import { FieldValue } from "firebase-admin/firestore";

import {
  type Migration,
  updateDocuments,
} from "../../../../src/services/migration_service.js";

export const migrate: Migration = (ctx) =>
  updateDocuments(
    ctx,
    ctx.firestore.collection("migration_test_items"),
    (doc) =>
      doc.get("title") === undefined
        ? undefined
        : { name: doc.get("title"), title: FieldValue.delete() },
  );
