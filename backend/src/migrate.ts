if (process.env.NODE_ENV !== "production") {
  process.env.FIREBASE_AUTH_EMULATOR_HOST ??= "localhost:9099";
  process.env.FIRESTORE_EMULATOR_HOST ??= "localhost:8888";
}

// 受け付ける引数は --apply だけで、渡さなければドライラン。--aply のような打ち間違いを
// 無視すると、書いたつもりでドライランだけが終わるので、ほかの引数が来たら何もせずに止める。
const args = process.argv.slice(2);
if (args.some((arg) => arg !== "--apply")) {
  console.error("--apply のほかの引数は受け付けません", {
    args,
  });
  process.exit(2);
}

// Firestore は読み込んだときに接続先を決めるので、エミュレータの指定より後に読み込む。
const { firestore } = await import("./clients/firebase.js");
const { runMigrations } = await import("./services/migration_service.js");

// ビルドすると、このファイルは dist/migrate.js に、マイグレーションは1本ずつ dist/migrations/ に出る。
const ok = await runMigrations(
  firestore,
  new URL("./migrations/", import.meta.url),
  { apply: args.includes("--apply") },
);

// 失敗を終了コードで返すと、Job の実行が失敗として残り、Actions の待ちも失敗で終わる。
// Firestore の接続が残っていても終わらせる。終わらないと Job がタイムアウトまで残る。
process.exit(ok ? 0 : 1);
