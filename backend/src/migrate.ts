if (process.env.NODE_ENV !== "production") {
  process.env.FIREBASE_AUTH_EMULATOR_HOST ??= "localhost:9099";
  process.env.FIRESTORE_EMULATOR_HOST ??= "localhost:8888";
}

// --apply のほかの引数を無視しない。--aply のような打ち間違いを無視すると、書いたつもりでドライランだけが終わるから。
const args = process.argv.slice(2);
if (args.some((arg) => arg !== "--apply")) {
  console.error("--apply のほかの引数は受け付けません", {
    args,
  });
  process.exit(2);
}

// Firestore を先頭で import しない。読み込んだときに接続先を決めるので、エミュレータの指定より前になるから。
const { firestore } = await import("./clients/firebase.js");
const { runMigrations } = await import("./services/migration_service.js");

// パスを固定しない。tsx で動かすときは src/migrations/ を、ビルドした後は tsup.config.ts が出す
// dist/migrations/ を読むから。
const ok = await runMigrations(
  firestore,
  new URL("./migrations/", import.meta.url),
  { apply: args.includes("--apply") },
);

// Firestore の接続が閉じるのを待たない。接続が残っていると、Job がタイムアウトまで終わらないから。
process.exit(ok ? 0 : 1);
