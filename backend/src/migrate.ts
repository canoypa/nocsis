if (process.env.NODE_ENV !== "production") {
  process.env.FIREBASE_AUTH_EMULATOR_HOST ??= "localhost:9099";
  process.env.FIRESTORE_EMULATOR_HOST ??= "localhost:8888";
}

// 引数を取り違えて書いてしまわないように、知らない引数では動かさない。既定はドライラン
const args = process.argv.slice(2);
if (args.some((arg) => arg !== "--apply")) {
  console.error("知らない引数です。書くときは --apply だけを渡します", {
    args,
  });
  process.exit(2);
}

// Firestore は読み込んだときに接続先を決めるので、エミュレータの指定より後に読み込む。
const { firestore } = await import("./clients/firebase.js");
const { runMigrations } = await import("./services/migration_service.js");

// マイグレーションはビルドで1本ずつ別のファイルになり、この隣の migrations/ に並ぶ。
const ok = await runMigrations(
  firestore,
  new URL("./migrations/", import.meta.url),
  { apply: args.includes("--apply") },
);

// 失敗を終了コードで返すと、Job の実行が失敗として残り、Actions の待ちも失敗で終わる。
// Firestore の接続が残っていても終わらせる。終わらないと Job がタイムアウトまで残る。
process.exit(ok ? 0 : 1);
