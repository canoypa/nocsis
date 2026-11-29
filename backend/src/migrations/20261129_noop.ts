import type { Migration } from "../services/migration_service.js";

// 何も変えない。デプロイからマイグレーションの Job まで通ることを確かめるためのもの
export const migrate: Migration = async () => ({});
