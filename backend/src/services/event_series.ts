import type { DateTime } from "luxon";

import { AppConfig } from "../config/app_config.js";
import {
  type EventTime,
  dateOf,
  daysBetween,
  instantOf,
  shiftDays,
} from "../utils/event_time.js";
import {
  firstStartFrom,
  isSamePattern,
  periodStart,
  pinRecurrence,
  startsOf,
  untilOf,
  withUntil,
} from "../utils/schedule.js";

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

/** 動かした先の日が、繰り返しに当たらない */
export class OffRecurrenceError extends Error {}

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
  const start = dateOf(content.start);
  const recurrence = pinRecurrence(content.recurrence, start);
  const first = firstStartFrom(recurrence, start);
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

const dayOf = (time: DateTime): string =>
  time.setZone(AppConfig.TIMEZONE).toISODate() as string;

/**
 * from から to までに少しでもかかるか。ちょうど from に終わるものと、to に始まるものは含まない。
 * 始まりと終わりが同じなら、始まる日時で決める
 */
export const overlaps = (
  { start, end }: EventContent,
  from: DateTime,
  to: DateTime,
): boolean =>
  instantOf(start) < to && (instantOf(end) > from || instantOf(start) >= from);

/** from から to までに少しでもかかる回。date は、繰り返しどおりなら始まる日 */
export const instancesIn = (
  series: EventSeries,
  from: DateTime,
  to: DateTime,
): { date: string; content: EventContent }[] => {
  const overrides = series.overrides ?? [];
  const overridden = new Set(overrides.map((o) => o.date));
  // 期間より前に始まり、期間にかかる回も拾う
  const days = daysBetween(dateOf(series.start), dateOf(series.end));
  const plain = seriesDates(series, dayOf(from.minus({ days })), dayOf(to))
    .filter((date) => !overridden.has(date))
    .map((date) => ({ date, content: plainInstance(series, date) }));
  // その回だけ日を動かしていることがあるので、繰り返しどおりの日が期間の外でも調べる
  const changed = overrides.flatMap((o) =>
    "cancelled" in o ? [] : [{ date: o.date, content: contentOf(o) }],
  );
  return [...plain, ...changed].filter(({ content }) =>
    overlaps(content, from, to),
  );
};

type Text = Pick<EventContent, "title" | "description" | "location">;

/** shown から content で変えた項目は content に、変えていない項目は others にする */
const changedText = (shown: Text, content: Text, others: Text): Text => {
  const pick = <Key extends keyof Text>(key: Key): Text[Key] =>
    content[key] === shown[key] ? others[key] : content[key];
  return {
    title: pick("title"),
    description: pick("description"),
    location: pick("location"),
  };
};

/** 変えた後の、最初の回を探し始める日 */
const seriesStartFrom = (
  series: EventSeries,
  recurrence: string,
  date: string,
  to: string,
): string => {
  const start = dateOf(series.start);
  if (date === start) return to;
  if (date === to) return start;
  // 第3水曜を第3木曜に動かすと、最初の月の回が、元の始まりより前になることがある
  const period = periodStart(recurrence, start);
  return firstStartFrom(series.recurrence, period) === start ? period : start;
};

/**
 * 全部の回を変える。content は date の回の新しい中身で、名前・説明・場所・日・時刻のうち、その回で変えた
 * ものだけを全部の回に当てる。その回だけの変更と取りやめは、繰り返しが同じなら残し、違えば残さない。
 * 返す instance は、変えた回か、その回が無くなればその後の最初の回
 */
export const changeAll = (
  series: EventSeries,
  date: string,
  content: EventContent & { recurrence: string },
): { series: EventSeries; date: string; instance: EventContent } => {
  const shown = instanceOn(series, date) ?? plainInstance(series, date);
  const contentDate = dateOf(content.start);
  const isDayMoved = dateOf(shown.start) !== contentDate;
  const newDate = isDayMoved ? contentDate : date;
  const recurrence = pinRecurrence(content.recurrence, newDate);
  const isPatternKept = isSamePattern(series.recurrence, recurrence);
  const start = dateOf(series.start);

  const shownThere = moveTo(shown, contentDate);
  const isTimeKept =
    isSame(shownThere.start, content.start) &&
    isSame(shownThere.end, content.end);
  const base = startSeries({
    ...moveTo(
      isTimeKept ? series : content,
      isPatternKept && date !== start
        ? start
        : seriesStartFrom(series, recurrence, date, newDate),
    ),
    ...changedText(shown, content, series),
    recurrence,
  });
  if (isDayMoved && !hasDate(base, newDate)) {
    throw new OffRecurrenceError(`${newDate} is not in ${recurrence}`);
  }

  const overrides = (isPatternKept ? (series.overrides ?? []) : []).flatMap(
    (override): EventOverride[] => {
      if (!hasDate(base, override.date)) return [];
      if ("cancelled" in override) return [override];
      const after = plainInstance(base, override.date);
      const next =
        override.date === date
          ? moveTo(content, isDayMoved ? date : contentDate)
          : rebase(override, plainInstance(series, override.date), after);
      return isSameContent(next, after)
        ? []
        : [{ date: override.date, ...contentOf(next) }];
    },
  );

  const changed = withOverrides(base, overrides);
  const first = firstDate(changed, newDate) ?? firstDate(changed);
  const instance = first && instanceOn(changed, first);
  if (!instance) {
    throw new EmptyRecurrenceError("every occurrence has been cancelled");
  }
  return { series: changed, date: first, instance };
};

/** その回だけ変えていた項目を残し、変えていなかった項目を新しい繰り返しに合わせる */
const rebase = (
  override: EventContent,
  before: EventContent,
  after: EventContent,
): EventContent => {
  const isTimeKept =
    isSame(override.start, before.start) && isSame(override.end, before.end);
  const { start, end } = isTimeKept ? after : override;
  return contentOf({ ...changedText(before, override, after), start, end });
};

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

/** from 以降で、取りやめていない最初の回の日。無ければ undefined */
const firstDate = (
  series: EventSeries,
  from = dateOf(series.start),
): string | undefined => {
  const next = (day: string) =>
    firstStartFrom(series.recurrence, dateOf(series.start), day);
  const cancelled = new Set(
    (series.overrides ?? []).filter((o) => "cancelled" in o).map((o) => o.date),
  );
  let date = next(from);
  while (date !== undefined && cancelled.has(date)) {
    date = next(addDays(date, 1));
  }
  return date;
};

/** 変えていない回のうち date 以降で最初のものと、その回だけ変えて date 以降に始まるもの */
export const nextInstances = (
  series: EventSeries,
  date: string,
): { date: string; content: EventContent }[] => {
  const overrides = series.overrides ?? [];
  const unchanged = withOverrides(
    series,
    overrides.map((o) => ({ date: o.date, cancelled: true })),
  );
  const next = firstDate(unchanged, date);
  return [
    ...(next === undefined
      ? []
      : [{ date: next, content: plainInstance(series, next) }]),
    ...overrides.flatMap((o) =>
      "cancelled" in o || dateOf(o.start) < date
        ? []
        : [{ date: o.date, content: contentOf(o) }],
    ),
  ];
};

/** すべての回を取りやめたか */
export const isEmpty = (series: EventSeries): boolean =>
  firstDate(series) === undefined;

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
