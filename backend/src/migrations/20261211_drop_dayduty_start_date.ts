import { FieldValue } from "firebase-admin/firestore";

import {
  type Migration,
  updateDocuments,
} from "../services/migration_service.js";

/**
 * グループに残る日直の開始日を消す。日直は帳簿から数え、開始日はどこからも読まない
 */
export const migrate: Migration = (ctx) =>
  updateDocuments(ctx, ctx.firestore.collection("groups"), (doc) =>
    doc.get("dayduty_start_date") === undefined
      ? undefined
      : { dayduty_start_date: FieldValue.delete() },
  );
