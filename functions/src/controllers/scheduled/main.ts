import type { ScheduledEvent } from "firebase-functions/scheduler";

/** 定期実行。処理はすべて backend の定期ジョブに移した。関数を消すまでの間、何もしない */
const main = async (_event: ScheduledEvent) => {};
export default main;
