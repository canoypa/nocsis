import type { ScheduledEvent } from "firebase-functions/scheduler";

// TODO(#2104): 関数ごと消す
/** 定期実行。処理はすべて backend の定期ジョブに移した。関数を消すまでの間、何もしない */
const main = async (_event: ScheduledEvent) => {};
export default main;
