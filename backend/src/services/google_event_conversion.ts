import type { calendar_v3 as CalendarV3 } from "@googleapis/calendar";
import { DateTime } from "luxon";

import { AppConfig } from "../config/app_config.js";
import {
  type EventTime,
  dateOf,
  daysBetween,
  instantOf,
  shiftDays,
  toEventDateTime,
} from "../utils/event_time.js";
import {
  isDateRecurrence,
  nthStart,
  pinRecurrence,
  withUntil,
} from "../utils/schedule.js";
import {
  type EventContent,
  type EventSeries,
  cancelOn,
  changeOn,
  isEmpty,
  seriesDates,
  startSeries,
} from "./event_series.js";

type GoogleEvent = CalendarV3.Schema$Event;

/** 変換したイベント。id は Google カレンダーでの ID */
export type ConvertedEvent = {
  id: string;
  event: EventContent | EventSeries;
};

/** Nocsis の形では表せないイベント */
export type UnsupportedEvent = {
  id: string;
  title: string;
  reason: string;
};

class UnsupportedError extends Error {}

const NO_TITLE = "（タイトルなし）";

const timeOf = (
  time: CalendarV3.Schema$EventDateTime | undefined,
): EventTime => {
  if (time?.date) return { date: time.date };
  if (time?.dateTime) return toEventDateTime(time.dateTime);
  throw new UnsupportedError("日時がない");
};

/** 終日のイベントの終わりが始まりより後でなければ、始まりの日だけのイベントにする */
const endOf = (event: GoogleEvent, start: EventTime): EventTime => {
  const end = timeOf(event.end);
  if ("date" in start && "date" in end) {
    return start.date < end.date ? end : shiftDays(start, 1);
  }
  if ("date" in start || "date" in end || instantOf(end) < instantOf(start)) {
    throw new UnsupportedError("終わりが始まりより前か、種類が違う");
  }
  return end;
};

const contentOf = (event: GoogleEvent): EventContent => {
  const start = timeOf(event.start);
  return {
    title: event.summary || NO_TITLE,
    ...(event.description ? { description: event.description } : {}),
    ...(event.location ? { location: event.location } : {}),
    start,
    end: endOf(event, start),
  };
};

/** iCalendar の日付か日時 (`20270113`、`20270113T100000`、`20270113T010000Z`) */
const parseIcalTime = (
  value: string,
  zone: string = AppConfig.TIMEZONE,
): DateTime => {
  const time = DateTime.fromISO(value, { zone }).setZone(AppConfig.TIMEZONE);
  if (!time.isValid) throw new UnsupportedError(`日時を読めない: ${value}`);
  return time;
};

/** UNTIL の日時から、その回まで含む日付を求める */
const untilDate = (until: string, start: EventTime): string => {
  const limit = parseIcalTime(until);
  const day = limit.toISODate() as string;
  if (!until.includes("T") || "date" in start) return day;
  // 最後の日の回が、UNTIL の時刻より後に始まるなら、その回は無い
  const { hour, minute, second } = instantOf(start);
  return limit.set({ hour, minute, second }) > limit
    ? dateOf(shiftDays({ date: day }, -1))
    : day;
};

/** 回数や日時で書いた終わりを、日付の UNTIL に直す */
const convertRule = (rule: string, start: EventTime): string => {
  const parts = rule.replace(/^RRULE:/, "").split(";");
  const valueOf = (name: string) =>
    parts.find((part) => part.startsWith(`${name}=`))?.slice(name.length + 1);
  const endless = `RRULE:${parts
    .filter((part) => !/^(COUNT|UNTIL)=/.test(part))
    .join(";")}`;
  if (!isDateRecurrence(endless)) {
    throw new UnsupportedError(`使えない繰り返し: ${rule}`);
  }
  const first = dateOf(start);
  const recurrence = pinRecurrence(endless, first);

  const count = valueOf("COUNT");
  if (count !== undefined) {
    return withUntil(recurrence, nthStart(recurrence, first, Number(count)));
  }
  const until = valueOf("UNTIL");
  return until === undefined
    ? recurrence
    : withUntil(recurrence, untilDate(until, start));
};

/** 1年を通して日本時間と同じ時差か */
const isJapanTime = (timeZone: string): boolean =>
  [1, 7].every(
    (month) =>
      DateTime.fromObject({ month }, { zone: timeZone }).offset === 540,
  );

/** EXDATE の1行 (`EXDATE;TZID=Asia/Tokyo:20270113T100000,...`) */
const parseExcluded = (line: string): EventTime[] => {
  const separator = line.lastIndexOf(":");
  const zone = /;TZID=([^;:]+)/.exec(line.slice(0, separator))?.[1];
  return line
    .slice(separator + 1)
    .split(",")
    .map((value) => {
      const time = parseIcalTime(value, zone);
      return value.includes("T")
        ? toEventDateTime(time.toISO() as string)
        : { date: time.toISODate() as string };
    });
};

/** time に始まる回が、繰り返しどおりにあるか。同じ日でも、時刻が違えば別の回 */
const hasStart = (series: EventSeries, time: EventTime): boolean => {
  const date = dateOf(time);
  const [expected] = seriesDates(series, date, date).map((day) =>
    shiftDays(series.start, daysBetween(dateOf(series.start), day)),
  );
  return (
    expected !== undefined &&
    "date" in expected === "date" in time &&
    instantOf(expected).equals(instantOf(time))
  );
};

const convertSeries = (master: GoogleEvent): EventSeries => {
  const lines = master.recurrence ?? [];
  const rules = lines.filter((line) => line.startsWith("RRULE:"));
  const excluded = lines.filter((line) => line.startsWith("EXDATE"));
  if (rules.length !== 1 || rules.length + excluded.length !== lines.length) {
    throw new UnsupportedError(`使えない繰り返し: ${lines.join(" ")}`);
  }
  const timeZone = master.start?.timeZone;
  if (master.start?.dateTime && timeZone && !isJapanTime(timeZone)) {
    throw new UnsupportedError(`日本時間でない繰り返し: ${timeZone}`);
  }

  const content = contentOf(master);
  const series = startSeries({
    ...content,
    recurrence: convertRule(rules[0], content.start),
  });
  // Google カレンダーは、繰り返しに当たらない日から始めても、その日を最初の回にする
  if (dateOf(series.start) !== dateOf(content.start)) {
    throw new UnsupportedError("最初の日が繰り返しに当たらない");
  }
  return excluded
    .flatMap(parseExcluded)
    .filter((time) => hasStart(series, time))
    .map(dateOf)
    .reduce(cancelOn, series);
};

/**
 * Google カレンダーのイベント (singleEvents=false で取ったもの) を、Nocsis の形に変える。
 * 表せないイベントは unsupported に理由をつけて返す
 */
export const convertGoogleEvents = (
  items: GoogleEvent[],
): { converted: ConvertedEvent[]; unsupported: UnsupportedEvent[] } => {
  const converted = new Map<string, ConvertedEvent["event"]>();
  const unsupported: UnsupportedEvent[] = [];

  const attempt = (item: GoogleEvent, convert: (id: string) => void) => {
    const id = item.id ?? "";
    try {
      convert(id);
    } catch (err) {
      unsupported.push({
        id,
        title: item.summary || NO_TITLE,
        reason: err instanceof Error ? err.message : String(err),
      });
    }
  };

  for (const item of items) {
    if (item.recurringEventId || item.status === "cancelled") continue;
    attempt(item, (id) => {
      converted.set(
        id,
        item.recurrence ? convertSeries(item) : contentOf(item),
      );
    });
  }

  for (const item of items) {
    const { recurringEventId: masterId } = item;
    if (!masterId) continue;
    attempt(item, (id) => {
      // 表せない繰り返しの、一部の回だけを取り込まない
      if (unsupported.some((event) => event.id === masterId)) {
        throw new UnsupportedError("元の繰り返しを取り込めない");
      }
      const master = converted.get(masterId);
      const originalStart = timeOf(item.originalStartTime);
      const date = dateOf(originalStart);
      const isCancelled = item.status === "cancelled";
      if (master && "recurrence" in master && hasStart(master, originalStart)) {
        converted.set(
          masterId,
          isCancelled
            ? cancelOn(master, date)
            : changeOn(master, date, contentOf(item)),
        );
      } else if (!isCancelled) {
        // 繰り返しのほうを変えて、当たらなくなった回も、Google カレンダーには残っている
        converted.set(id, contentOf(item));
      }
    });
  }

  return {
    converted: [...converted]
      // すべての回を取りやめたイベントは、Google カレンダーにも出ない
      .filter(([, event]) => !("recurrence" in event && isEmpty(event)))
      .map(([id, event]) => ({ id, event })),
    unsupported,
  };
};
