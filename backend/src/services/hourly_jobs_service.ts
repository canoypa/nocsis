import type { DateTime } from "luxon";

import { AppConfig } from "../config/app_config.js";
import { finalizeAllDayduty } from "./dayduty_finalize_service.js";
import { notifyAllDayduty } from "./dayduty_notify_service.js";

type HourlyJob = {
  /** 日本時間のこの時に動かす。なければ毎時 */
  hour?: number;
  /** 動かせなかったグループの ID を返す */
  run: (now: DateTime<true>) => Promise<string[]>;
};

/**
 * Cloud Scheduler の無料枠に収めるため、定期の仕事は毎時の1回の呼び出しから時刻で振り分ける
 */
const jobs: Record<string, HourlyJob> = {
  // 何度呼んでも、まだ書いていない日だけを書く。毎時呼んで、止まった回を次の回で追いつく
  "dayduty-finalize": { run: finalizeAllDayduty },
  "dayduty-notify": { hour: 7, run: notifyAllDayduty },
};

/**
 * now の時刻に動かす仕事を動かす。失敗した仕事の名前を返す。失敗したグループは各仕事がログに残す
 *
 * 1つの仕事が失敗しても、ほかの仕事は動かす
 */
export const runHourlyJobs = async (now: DateTime<true>): Promise<string[]> => {
  const hour = now.setZone(AppConfig.TIMEZONE).hour;
  const due = Object.entries(jobs).filter(
    ([, job]) => job.hour === undefined || job.hour === hour,
  );
  const results = await Promise.all(
    due.map(async ([name, job]) => {
      try {
        return (await job.run(now)).length === 0 ? [] : [name];
      } catch (err) {
        console.error("定期の仕事に失敗しました", { job: name, err });
        return [name];
      }
    }),
  );
  return results.flat();
};
