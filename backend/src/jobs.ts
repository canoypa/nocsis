import { DateTime } from "luxon";

if (process.env.NODE_ENV !== "production") {
  process.env.FIREBASE_AUTH_EMULATOR_HOST ??= "localhost:9099";
  process.env.FIRESTORE_EMULATOR_HOST ??= "localhost:8888";
}

// Firestore は読み込んだときに接続先を決めるので、エミュレータの指定より後に読み込む。
const { runScheduledJob } =
  await import("./services/scheduled_jobs_service.js");

const ok = await runScheduledJob(process.argv[2], DateTime.now());

// 失敗を終了コードで返すと、Job の実行が失敗として残り、maxRetries で再試行される。
// Firestore の接続が残っていても終わらせる。終わらないと Job がタイムアウトまで残る。
process.exit(ok ? 0 : 1);
