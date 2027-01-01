import { DateTime } from "luxon";

import { AppConfig } from "../config/app_config.js";

/**
 * イベントの始まりか終わり。形は Google Calendar API の Event と同じで、終日は日付、時刻があれば
 * 日本時間の日時 (`YYYY-MM-DDTHH:mm:ss+09:00`)
 */
export type EventTime = { date: string } | { dateTime: string };

/** 終日なら、その日の始まり */
export const instantOf = (time: EventTime): DateTime =>
  DateTime.fromISO("date" in time ? time.date : time.dateTime, {
    zone: AppConfig.TIMEZONE,
  });

/** 日本時間の日付 (YYYY-MM-DD) */
export const dateOf = (time: EventTime): string =>
  "date" in time ? time.date : time.dateTime.slice(0, 10);

/** どの時差で書いた日時も、日本時間の同じ形にそろえる */
export const toEventDateTime = (dateTime: string): EventTime => ({
  dateTime: DateTime.fromISO(dateTime, { zone: AppConfig.TIMEZONE })
    .startOf("second")
    .toISO({ suppressMilliseconds: true }) as string,
});

/** API の date か dateTime の一方だけが入る形から直す */
export const toEventTime = ({
  date,
  dateTime = "",
}: {
  date?: string;
  dateTime?: string;
}): EventTime => (date === undefined ? toEventDateTime(dateTime) : { date });

/** 時刻を変えずに、days 日ずらす */
export const shiftDays = (time: EventTime, days: number): EventTime => {
  const shifted = instantOf(time).plus({ days });
  return "date" in time
    ? { date: shifted.toISODate() as string }
    : toEventDateTime(shifted.toISO() as string);
};

/** from から to までの日数 (YYYY-MM-DD) */
export const daysBetween = (from: string, to: string): number =>
  instantOf({ date: to }).diff(instantOf({ date: from }), "days").days;
