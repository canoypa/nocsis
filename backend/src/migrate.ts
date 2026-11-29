if (process.env.NODE_ENV !== "production") {
  process.env.FIREBASE_AUTH_EMULATOR_HOST ??= "localhost:9099";
  process.env.FIRESTORE_EMULATOR_HOST ??= "localhost:8888";
}

// 引数は --apply だけを受け付ける。--aply のような打ち間違いを黙って無視すると、書いたつもりで
// ドライランだけが終わってしまうので、ほかの引数が来たら止める。
const args = process.argv.slice(2);
if (args.some((arg) => arg !== "--apply")) {
  console.error("--apply のほかの引数は受け付けません", {
    args,
  });
  process.exit(2);
}

// Firestore は読み込んだときに接続先を決めるので、エミュレータを指定した後に読み込む。
const { firestore } = await import("./clients/firebase.js");
const { runMigrations } = await import("./services/migration_service.js");

// マイグレーションは、このファイルからの相対パスで探す。tsx で動かすときは src/migrations/、
// ビルドした後は dist/migrations/ (tsup.config.ts が出力する) になる。
const ok = await runMigrations(
  firestore,
  new URL("./migrations/", import.meta.url),
  { apply: args.includes("--apply") },
);

// Firestore の接続が残っているとプロセスが終わらず、Job がタイムアウトまで残る。そのため process.exit で終わらせる。
process.exit(ok ? 0 : 1);
