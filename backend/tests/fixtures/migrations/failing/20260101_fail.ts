import type { Migration } from "../../../../src/services/migration_service.js";

export const migrate: Migration = async () => {
  throw new Error("失敗するマイグレーション");
};
