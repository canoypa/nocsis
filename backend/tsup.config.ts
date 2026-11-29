import { readdirSync } from "node:fs";

import { defineConfig } from "tsup";

import { migrationName } from "./src/services/migration_files.js";

// マイグレーションを migrate.js に束ねない。migrate.js は dist/migrations/ のファイルを1本ずつ読むから。
const migrations = Object.fromEntries(
  readdirSync("src/migrations").flatMap((file) => {
    const name = migrationName(file);
    return name === undefined
      ? []
      : [[`migrations/${name}`, `src/migrations/${file}`]];
  }),
);

export default defineConfig({
  entry: {
    main: "src/main.ts",
    jobs: "src/jobs.ts",
    migrate: "src/migrate.ts",
    source_map_worker: "src/services/source_map_worker.ts",
    ...migrations,
  },
  clean: true,
  format: "esm",
  sourcemap: true,
});
