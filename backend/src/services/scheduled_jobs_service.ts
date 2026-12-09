import type { DateTime } from "luxon";

import { cleanupAnonymousUsers } from "./anonymous_users_cleanup_service.js";
import { finalizeAllDayduty } from "./dayduty_finalize_service.js";
import { notifyAllDayduty } from "./dayduty_notify_service.js";
import { notifyAllEvents } from "./event_notify_service.js";

/**
 * 定期ジョブ。再試行や手での再実行で何度動いても同じ結果になるように作る。
 * 動かせなかったグループの ID を返す
 */
type ScheduledJob = (now: DateTime<true>) => Promise<string[]>;

/**
 * ジョブごとに Cloud Run Job を1つ置き、Job は引数でここからジョブを選ぶ
 */
const jobs: Record<string, ScheduledJob> = {
  // まだ書いていない日だけを書くので、止まった日は次の実行で追いつく
  "dayduty-finalize": finalizeAllDayduty,
  "dayduty-notify": notifyAllDayduty,
  "events-notify": notifyAllEvents,
  "anonymous-users-cleanup": cleanupAnonymousUsers,
};

export class UnknownScheduledJobError extends Error {
  constructor(name: string | undefined) {
    super(`定期ジョブ ${name} はありません`);
  }
}

/**
 * 名前のジョブを動かす。すべてのグループで済ませられたら true を返す。失敗したグループは各ジョブがログに残す
 */
export const runScheduledJob = async (
  name: string | undefined,
  now: DateTime<true>,
): Promise<boolean> => {
  const run =
    name !== undefined && Object.hasOwn(jobs, name) ? jobs[name] : undefined;
  if (run === undefined) throw new UnknownScheduledJobError(name);

  try {
    return (await run(now)).length === 0;
  } catch (err) {
    console.error("定期ジョブに失敗しました", { job: name, err });
    return false;
  }
};
