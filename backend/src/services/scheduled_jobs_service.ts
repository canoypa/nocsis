import type { DateTime } from "luxon";

import { finalizeAllDayduty } from "./dayduty_finalize_service.js";
import { notifyAllDayduty } from "./dayduty_notify_service.js";

/**
 * 定期の仕事。呼ばれるたびに動かすので、何度呼ばれても、間が空いても同じ結果になるように作る。
 * 動かせなかったグループの ID を返す
 */
type ScheduledJob = (now: DateTime<true>) => Promise<string[]>;

/**
 * Cloud Scheduler の無料枠に収めるため、定期の仕事は1つの呼び出しからまとめて動かす
 */
const jobs: Record<string, ScheduledJob> = {
  // まだ書いていない日だけを書くので、止まった回は次の回で追いつく
  "dayduty-finalize": finalizeAllDayduty,
  "dayduty-notify": notifyAllDayduty,
};

/**
 * 定期の仕事をすべて動かす。失敗した仕事の名前を返す。失敗したグループは各仕事がログに残す
 *
 * 1つの仕事が失敗しても、ほかの仕事は動かす
 */
export const runScheduledJobs = async (
  now: DateTime<true>,
): Promise<string[]> => {
  const results = await Promise.all(
    Object.entries(jobs).map(async ([name, run]) => {
      try {
        return (await run(now)).length === 0 ? [] : [name];
      } catch (err) {
        console.error("定期の仕事に失敗しました", { job: name, err });
        return [name];
      }
    }),
  );
  return results.flat();
};
