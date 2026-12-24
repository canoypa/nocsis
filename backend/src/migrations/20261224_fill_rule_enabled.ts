import {
  type Migration,
  updateDocuments,
} from "../services/migration_service.js";

/** 有効かどうかの項目が無い日直の決まりに、有効と書き込む */
export const migrate: Migration = (ctx) =>
  updateDocuments(ctx, ctx.firestore.collectionGroup("dayduty_rules"), (doc) =>
    doc.get("enabled") === undefined ? { enabled: true } : undefined,
  );
