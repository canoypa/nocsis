import { DateTime } from "luxon";
import { RRuleTemporal } from "rrule-temporal";

/**
 * 終日の予定の日付と繰り返し。Google Calendar API の Event の start・end・recurrence と同じ意味
 * (iCalendar の DTSTART・DTEND・RRULE)
 */
export type AllDaySchedule = {
  /** 始まりの日。繰り返す予定では最初の回の日 */
  start?: { date: string };
  /** 終わりの日の翌日。その日を含まない */
  end?: { date: string };
  /** `RRULE:...` の1行。繰り返しの終わりは UNTIL */
  recurrence?: string;
};

// RFC 5545 は DTSTART が RRULE に合わないときの結果を決めていない。開始日のない繰り返しは、
// 遠い過去の固定の日から展開し、合わないかもしれない最初の回を使う範囲の外に置く
const UNANCHORED_START = "1970-01-01";

const toDateTime = (date: string) => DateTime.fromISO(date, { zone: "utc" });

const toIsoDate = (date: DateTime): string => date.toISODate() as string;

/** 繰り返しの文字列を検証する。読めなければ例外 */
export const parseRecurrence = (recurrence: string, start: string) =>
  new RRuleTemporal({
    rruleString: `DTSTART;VALUE=DATE:${start.replaceAll("-", "")}\n${recurrence}`,
  });

/**
 * from から to まで (両端を含む、YYYY-MM-DD) のうち、予定に当たる日を返す
 */
export const datesOf = (
  schedule: AllDaySchedule,
  from: string,
  to: string,
): Set<string> => {
  const start = schedule.start?.date;
  const days =
    start && schedule.end
      ? toDateTime(schedule.end.date).diff(toDateTime(start), "days").days
      : 1;

  const starts = schedule.recurrence
    ? parseRecurrence(schedule.recurrence, start ?? UNANCHORED_START)
        .between(
          // 範囲より前に始まり、範囲にかかる回も拾う
          toDateTime(from)
            .minus({ days: days - 1 })
            .toJSDate(),
          toDateTime(to).toJSDate(),
          true,
        )
        .map((occurrence) => occurrence.toPlainDate().toString())
    : start
      ? [start]
      : [];

  const dates = new Set<string>();
  for (const first of starts) {
    for (let i = 0; i < days; i++) {
      const date = toIsoDate(toDateTime(first).plus({ days: i }));
      if (from <= date && date <= to) dates.add(date);
    }
  }
  return dates;
};
