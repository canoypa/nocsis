import {
  type EventTime,
  dateOf,
  daysBetween,
  instantOf,
  shiftDays,
} from "../utils/event_time.js";
import { firstStartFrom, startsOf } from "../utils/schedule.js";

/** 1回分のイベントの中身 */
export type EventContent = {
  title: string;
  description?: string;
  location?: string;
  start: EventTime;
  end: EventTime;
};

/** その回だけの変更。date は、繰り返しどおりなら始まる日 */
export type EventOverride =
  | { date: string; cancelled: true }
  | ({ date: string } & EventContent);

/** 繰り返しに当たる回が1回もない */
export class EmptyRecurrenceError extends Error {}

/** 繰り返すイベントの全部の回。start と end は最初の回のもの */
export type EventSeries = EventContent & {
  recurrence: string;
  overrides?: EventOverride[];
};

const isSame = (a: EventTime, b: EventTime): boolean =>
  dateOf(a) === dateOf(b) &&
  "date" in a === "date" in b &&
  instantOf(a).equals(instantOf(b));

const isSameContent = (a: EventContent, b: EventContent): boolean =>
  a.title === b.title &&
  a.description === b.description &&
  a.location === b.location &&
  isSame(a.start, b.start) &&
  isSame(a.end, b.end);

// 項目が無いことで「付けない」を表すので、undefined の項目を書かない
export const contentOf = ({
  title,
  description,
  location,
  start,
  end,
}: EventContent): EventContent => ({
  title,
  ...(description === undefined ? {} : { description }),
  ...(location === undefined ? {} : { location }),
  start,
  end,
});

const addDays = (date: string, days: number): string =>
  dateOf(shiftDays({ date }, days));

const moveTo = <Content extends EventContent>(
  content: Content,
  date: string,
): Content => {
  const days = daysBetween(dateOf(content.start), date);
  return {
    ...content,
    start: shiftDays(content.start, days),
    end: shiftDays(content.end, days),
  };
};

/** 繰り返しに当たらない日に始めようとしたときは、その後の最初の回から始める */
export const startSeries = (
  content: EventContent & { recurrence: string },
): EventSeries => {
  const { recurrence } = content;
  const first = firstStartFrom(recurrence, dateOf(content.start));
  if (first === undefined) {
    throw new EmptyRecurrenceError(`${recurrence} has no occurrences`);
  }
  return { ...contentOf(moveTo(content, first)), recurrence };
};

/** 各回の、繰り返しどおりなら始まる日のうち、from から to まで (両端を含む) のもの */
export const seriesDates = (
  { start, recurrence }: EventSeries,
  from: string,
  to: string,
): string[] =>
  startsOf({ start: { date: dateOf(start) }, recurrence }, from, to);

const hasDate = (series: EventSeries, date: string): boolean =>
  seriesDates(series, date, date).length > 0;

const plainInstance = (series: EventSeries, date: string): EventContent =>
  contentOf(moveTo(series, date));

/** date の回の中身。その日に回がないか、取りやめていれば undefined */
export const instanceOn = (
  series: EventSeries,
  date: string,
): EventContent | undefined => {
  if (!hasDate(series, date)) return undefined;
  const override = series.overrides?.find((o) => o.date === date);
  if (override === undefined) return plainInstance(series, date);
  return "cancelled" in override ? undefined : contentOf(override);
};

const withOverrides = (
  series: EventSeries,
  overrides: EventOverride[],
): EventSeries => ({
  ...contentOf(series),
  recurrence: series.recurrence,
  ...(overrides.length === 0 ? {} : { overrides }),
});

const putOverride = (
  series: EventSeries,
  override: EventOverride,
): EventSeries =>
  withOverrides(series, [
    ...(series.overrides ?? []).filter((o) => o.date !== override.date),
    override,
  ]);

/** date の回だけを取りやめる */
export const cancelOn = (series: EventSeries, date: string): EventSeries =>
  putOverride(series, { date, cancelled: true });

/** date の回だけの中身を変える */
export const changeOn = (
  series: EventSeries,
  date: string,
  content: EventContent,
): EventSeries => putOverride(series, { date, ...contentOf(content) });

/**
 * 全部の回を変える。content は date の回の新しい中身で、その回で変えた分だけを全部の回に当てる。
 * 変えた後の繰り返しに当たらなくなった回の変更は残さない。返す date は、変えた回の新しい日
 */
export const changeAll = (
  series: EventSeries,
  date: string,
  content: EventContent & { recurrence: string },
): { series: EventSeries; date: string } => {
  const shown = instanceOn(series, date) ?? plainInstance(series, date);
  const days = daysBetween(dateOf(shown.start), dateOf(content.start));
  const isMoved =
    !isSame(shown.start, content.start) || !isSame(shown.end, content.end);
  const first = isMoved
    ? moveTo(content, addDays(dateOf(series.start), days))
    : series;
  const base = startSeries({
    ...content,
    start: first.start,
    end: first.end,
  });

  const overrides = (series.overrides ?? []).flatMap(
    (override): EventOverride[] => {
      const newDate = addDays(override.date, days);
      if (!hasDate(base, newDate)) return [];
      if ("cancelled" in override) return [{ date: newDate, cancelled: true }];
      const after = plainInstance(base, newDate);
      const next =
        override.date === date
          ? contentOf(content)
          : rebase(override, plainInstance(series, override.date), after, days);
      return isSameContent(next, after) ? [] : [{ date: newDate, ...next }];
    },
  );
  const moved = addDays(date, days);
  return {
    series: withOverrides(base, overrides),
    // 間隔を変えると、変えた回の日が繰り返しに当たらなくなることがある
    date: hasDate(base, moved) ? moved : dateOf(base.start),
  };
};

/** その回だけ変えていた項目を残し、変えていなかった項目を新しい繰り返しに合わせる */
const rebase = (
  override: EventContent,
  before: EventContent,
  after: EventContent,
  days: number,
): EventContent => {
  const isTimeKept =
    isSame(override.start, before.start) && isSame(override.end, before.end);
  const pick = <Key extends "title" | "description" | "location">(
    key: Key,
  ): EventContent[Key] =>
    override[key] === before[key] ? after[key] : override[key];
  return contentOf({
    title: pick("title"),
    description: pick("description"),
    location: pick("location"),
    start: isTimeKept ? after.start : shiftDays(override.start, days),
    end: isTimeKept ? after.end : shiftDays(override.end, days),
  });
};

const withUntil = (recurrence: string, date: string): string =>
  [
    ...recurrence.split(";").filter((part) => !part.startsWith("UNTIL=")),
    `UNTIL=${date.replaceAll("-", "")}`,
  ].join(";");

/** date の回の前で2つに分ける。date が最初の回なら、前は無い */
export const splitAt = (
  series: EventSeries,
  date: string,
): { before?: EventSeries; after: EventSeries } => {
  const overrides = series.overrides ?? [];
  const after = withOverrides(
    moveTo(series, date),
    overrides.filter((o) => o.date >= date),
  );
  if (date <= dateOf(series.start)) return { after };
  const before = withOverrides(
    {
      ...series,
      recurrence: withUntil(series.recurrence, addDays(date, -1)),
    },
    overrides.filter((o) => o.date < date),
  );
  return { before, after };
};

const untilOf = (recurrence: string): string | undefined =>
  /UNTIL=(\d{4})(\d{2})(\d{2})/.exec(recurrence)?.slice(1).join("-");

/** すべての回を取りやめたか */
export const isEmpty = (series: EventSeries): boolean => {
  const start = dateOf(series.start);
  const cancelled = new Set(
    (series.overrides ?? []).filter((o) => "cancelled" in o).map((o) => o.date),
  );
  let date: string | undefined = start;
  while (date !== undefined && cancelled.has(date)) {
    date = firstStartFrom(series.recurrence, start, addDays(date, 1));
  }
  return date === undefined;
};

/** どの回もこの日時までに終わる。終わりのない繰り返しなら undefined */
export const endOfSeries = (series: EventSeries): Date | undefined => {
  const until = untilOf(series.recurrence);
  if (until === undefined) return undefined;
  const ends = (series.overrides ?? []).flatMap((o) =>
    "cancelled" in o ? [] : [instantOf(o.end).toMillis()],
  );
  return new Date(
    Math.max(instantOf(moveTo(series, until).end).toMillis(), ...ends),
  );
};
