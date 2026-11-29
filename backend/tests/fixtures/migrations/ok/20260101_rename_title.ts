import { FieldValue } from "firebase-admin/firestore";

import {
  type Migration,
  updateDocuments,
} from "../../../../src/services/migration_service.js";

// 古い形 { title } を新しい形 { name } に直す。新しい形のものは書かない
export const migrate: Migration = (ctx) =>
  updateDocuments(
    ctx,
    ctx.firestore.collection("migration_test_items"),
    (doc) =>
      doc.get("title") === undefined
        ? undefined
        : { name: doc.get("title"), title: FieldValue.delete() },
  );
