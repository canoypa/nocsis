import type { calendar_v3 as CalendarV3 } from "@googleapis/calendar";
import { DateTime } from "luxon";

import { AppConfig } from "../config/app_config.js";
import {
  type EventTime,
  dateOf,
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

const contentOf = (event: GoogleEvent): EventContent => ({
  title: event.summary || NO_TITLE,
  ...(event.description ? { description: event.description } : {}),
  ...(event.location ? { location: event.location } : {}),
  start: timeOf(event.start),
  end: timeOf(event.end),
});

/** iCalendar の日付か日時 (`20270113`、`20270113T100000`、`20270113T010000Z`) */
const parseIcalTime = (value: string): DateTime => {
  const time = DateTime.fromISO(value, { zone: AppConfig.TIMEZONE });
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
    .flatMap((line) => line.slice(line.lastIndexOf(":") + 1).split(","))
    .map((value) => parseIcalTime(value).toISODate() as string)
    .filter((date) => seriesDates(series, date, date).length > 0)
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
    // 表せない繰り返しの、一部の回だけを取り込まない
    if (!masterId || unsupported.some(({ id }) => id === masterId)) continue;
    attempt(item, (id) => {
      const master = converted.get(masterId);
      const date = dateOf(timeOf(item.originalStartTime));
      const isCancelled = item.status === "cancelled";
      if (
        master &&
        "recurrence" in master &&
        seriesDates(master, date, date).length > 0
      ) {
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
    converted: [...converted].map(([id, event]) => ({ id, event })),
    unsupported,
  };
};
