import { DateTime } from "luxon";
import { RRuleTemporal } from "rrule-temporal";

/**
 * 予定の日付と繰り返し (iCalendar の DTSTART・DTEND・RRULE)。日付の形は Google Calendar API の
 * Event と同じで、時刻のある予定は `{dateTime}` で区別する。今は日付だけを扱う
 */
export type Schedule = {
  /** 始まりの日。繰り返す予定では最初の回の日 */
  start?: { date: string };
  /** 終わりの日の翌日。その日を含まない */
  end?: { date: string };
  /** RRULE の1行 (`RRULE:...`)。繰り返しの終わりは UNTIL */
  recurrence?: string;
};

// RFC 5545 は DTSTART が RRULE に合わないときの結果を決めていない。開始日のない繰り返しは、
// 遠い過去の固定の日から展開し、合わないかもしれない最初の回を使う範囲の外に置く
const UNANCHORED_START = "1970-01-01";

const toDateTime = (date: string) => DateTime.fromISO(date, { zone: "utc" });

const toIsoDate = (date: DateTime): string => date.toISODate() as string;

const parseRecurrence = (recurrence: string, start: string) =>
  new RRuleTemporal({
    rruleString: `DTSTART;VALUE=DATE:${start.replaceAll("-", "")}\n${recurrence}`,
  });

const DATE_FREQUENCIES = new Set(["DAILY", "WEEKLY", "MONTHLY", "YEARLY"]);

/** どの日から数え始めても、当たる日が変わらない */
const isUnanchored = (rule: ReturnType<RRuleTemporal["options"]>): boolean => {
  if (rule.count !== undefined || rule.interval !== 1) return false;
  switch (rule.freq) {
    case "DAILY":
      return true;
    case "WEEKLY":
      return Boolean(rule.byDay);
    case "MONTHLY":
      return Boolean(rule.byDay || rule.byMonthDay);
    case "YEARLY":
      return Boolean(
        rule.byYearDay || (rule.byMonth && (rule.byDay || rule.byMonthDay)),
      );
    default:
      return false;
  }
};

/**
 * 繰り返しを展開できる形か。日単位の繰り返しで、開始日があれば開始日が最初の回になり、
 * なければ数え始めの日によらない
 */
export const isExpandable = ({ start, recurrence }: Schedule): boolean => {
  if (!recurrence) return true;
  let rule: RRuleTemporal;
  try {
    rule = parseRecurrence(recurrence, start?.date ?? UNANCHORED_START);
  } catch {
    return false;
  }
  const options = rule.options();
  if (!DATE_FREQUENCIES.has(options.freq)) return false;
  if (!start) return isUnanchored(options);
  const first = toDateTime(start.date).toJSDate();
  return rule.between(first, first, true).length === 1;
};

const listOf = (item: string): RegExp => new RegExp(`^${item}(,${item})*$`);

// 範囲外の値は、エラーにならずに無視されて別の繰り返しになる。西暦でない暦 (RSCALE) は展開に時間がかかる
const DATE_PARTS = new Map<string, RegExp>([
  ["FREQ", /^(DAILY|WEEKLY|MONTHLY|YEARLY)$/],
  ["INTERVAL", /^[1-9]\d{0,2}$/],
  ["UNTIL", /^\d{8}$/],
  ["WKST", /^(MO|TU|WE|TH|FR|SA|SU)$/],
  ["BYDAY", listOf("([+-]?[1-5])?(MO|TU|WE|TH|FR|SA|SU)")],
  ["BYMONTHDAY", listOf("[+-]?([1-9]|[12]\\d|3[01])")],
  ["BYMONTH", listOf("([1-9]|1[0-2])")],
  ["BYSETPOS", listOf("[+-]?[1-9]\\d{0,2}")],
]);

const partsOf = (recurrence: string): [string, string][] =>
  recurrence
    .replace(/^RRULE:/, "")
    .split(";")
    .map((part) => part.split("=", 2) as [string, string]);

const toRecurrence = (parts: [string, string][]): string =>
  `RRULE:${parts.map((part) => part.join("=")).join(";")}`;

/** 繰り返しの最後の日 (その日を含む、YYYY-MM-DD)。終わりがなければ undefined */
export const untilOf = (recurrence: string): string | undefined => {
  const until = partsOf(recurrence).find(([name]) => name === "UNTIL");
  return until && toIsoDate(DateTime.fromFormat(until[1], "yyyyMMdd"));
};

/** 繰り返しの最後の日を date (その日を含む) に変える */
export const withUntil = (recurrence: string, date: string): string =>
  toRecurrence([
    ...partsOf(recurrence).filter(([name]) => name !== "UNTIL"),
    ["UNTIL", date.replaceAll("-", "")],
  ]);

/**
 * 日付だけで決まる繰り返しか。日単位の繰り返しで、終わりは日付の UNTIL (その日を含む) で書き、
 * 回数や時刻を指定しない。名前と値は大文字で書く
 */
export const isDateRecurrence = (recurrence: string): boolean => {
  if (!recurrence.startsWith("RRULE:")) return false;
  const list = recurrence.slice("RRULE:".length).split(";");
  const parts = new Map(partsOf(recurrence));
  const isKnown = list.every((part) => {
    const [name, value, ...rest] = part.split("=");
    return rest.length === 0 && DATE_PARTS.get(name)?.test(value ?? "");
  });
  if (!isKnown || parts.size !== list.length || !parts.has("FREQ")) {
    return false;
  }
  const until = parts.get("UNTIL");
  if (until && !DateTime.fromFormat(until, "yyyyMMdd").isValid) return false;
  // 「第3」のような順番は、月か年の中でしか決まらない
  const isOrdinal = /\d/.test(parts.get("BYDAY") ?? "");
  if (isOrdinal && !/^(MONTHLY|YEARLY)$/.test(parts.get("FREQ") ?? "")) {
    return false;
  }
  try {
    parseRecurrence(recurrence, UNANCHORED_START);
    return true;
  } catch {
    return false;
  }
};

const WEEKDAYS = ["MO", "TU", "WE", "TH", "FR", "SA", "SU"];

/** 曜日や日の指定がなく、数え始めの日で当たる日が決まる繰り返しに、その日の曜日や日を書き足す */
export const pinRecurrence = (recurrence: string, start: string): string => {
  const parts = new Map(partsOf(recurrence));
  const lacks = (...names: string[]) => !names.some((name) => parts.has(name));
  const { weekday, day, month } = toDateTime(start);
  const freq = parts.get("FREQ");
  if (freq === "WEEKLY" && lacks("BYDAY")) {
    parts.set("BYDAY", WEEKDAYS[weekday - 1]);
  }
  if (freq === "MONTHLY" && lacks("BYDAY", "BYMONTHDAY")) {
    parts.set("BYMONTHDAY", String(day));
  }
  if (freq === "YEARLY" && lacks("BYDAY", "BYMONTHDAY")) {
    if (lacks("BYMONTH")) parts.set("BYMONTH", String(month));
    parts.set("BYMONTHDAY", String(day));
  }
  return toRecurrence([...parts]);
};

/** 終わりを除いて、同じ繰り返しか */
export const isSamePattern = (a: string, b: string): boolean => {
  const [x, y] = [a, b].map((recurrence) => {
    const parts = new Map([
      ["INTERVAL", "1"],
      ["WKST", "MO"],
      ...partsOf(recurrence),
    ]);
    parts.delete("UNTIL");
    return [...parts]
      .map(([name, value]) => `${name}=${value.split(",").toSorted().join()}`)
      .toSorted()
      .join(";");
  });
  return x === y;
};

/** 繰り返しの単位で date を含む期間 (週・月・年) の、最初の日。毎日なら date */
export const periodStart = (recurrence: string, date: string): string => {
  const parts = new Map(partsOf(recurrence));
  const day = toDateTime(date);
  switch (parts.get("FREQ")) {
    case "WEEKLY": {
      const weekStart = WEEKDAYS.indexOf(parts.get("WKST") ?? "MO") + 1;
      return toIsoDate(day.minus({ days: (day.weekday - weekStart + 7) % 7 }));
    }
    case "MONTHLY":
      return toIsoDate(day.startOf("month"));
    case "YEARLY":
      return toIsoDate(day.startOf("year"));
    default:
      return date;
  }
};

// rrule-temporal は、1回の展開で調べる日が1万を超えると throw する
const EXPAND_YEARS = 20;

/**
 * それぞれの回の始まりの日のうち、from から to まで (両端を含む、YYYY-MM-DD) のものを、早い順に返す
 */
export const startsOf = (
  { start, recurrence }: Pick<Schedule, "start" | "recurrence">,
  from: string,
  to: string,
): string[] => {
  if (!recurrence) {
    return start && from <= start.date && start.date <= to ? [start.date] : [];
  }
  const rule = parseRecurrence(recurrence, start?.date ?? UNANCHORED_START);
  const last = toDateTime(to);
  const starts: string[] = [];
  for (let first = toDateTime(from); first <= last;) {
    const next = first.plus({ years: EXPAND_YEARS });
    const end = DateTime.min(next.minus({ days: 1 }), last);
    for (const start of rule.between(first.toJSDate(), end.toJSDate(), true)) {
      starts.push(start.toPlainDate().toString());
    }
    first = next;
  }
  return starts;
};

/** start から数え始めた繰り返しの、from 以降で最初の回の日。もう無ければ undefined */
export const firstStartFrom = (
  recurrence: string,
  start: string,
  from = start,
): string | undefined => {
  const rule = parseRecurrence(recurrence, start);
  try {
    const next = rule.next(toDateTime(from).toJSDate(), true);
    return next?.toPlainDate().toString();
  } catch {
    // 2月30日のように一度も当たらない繰り返しは、null でなく、調べる回数の上限で throw される
    return undefined;
  }
};

/**
 * from から to まで (両端を含む、YYYY-MM-DD) のうち、予定に当たる日を返す
 */
export const datesOf = (
  schedule: Schedule,
  from: string,
  to: string,
): Set<string> => {
  const start = schedule.start?.date;
  const days =
    start && schedule.end
      ? toDateTime(schedule.end.date).diff(toDateTime(start), "days").days
      : 1;

  // 範囲より前に始まり、範囲にかかる回も拾う
  const starts = startsOf(
    schedule,
    toIsoDate(toDateTime(from).minus({ days: days - 1 })),
    to,
  );

  const dates = new Set<string>();
  for (const first of starts) {
    // 長い休みの1日ずつを調べるときに、休みの日数だけ繰り返さないよう、範囲と重なる日だけを並べる
    const last = toIsoDate(toDateTime(first).plus({ days: days - 1 }));
    const end = toDateTime(last < to ? last : to);
    for (
      let date = toDateTime(first > from ? first : from);
      date <= end;
      date = date.plus({ days: 1 })
    ) {
      dates.add(toIsoDate(date));
    }
  }
  return dates;
};

// 続く日数を数えるときに、調べる範囲の前後へ見に行く日数。これより長く続く分は数えない
const RUN_MARGIN_DAYS = 366;

/**
 * from から to まで (両端を含む、YYYY-MM-DD) の予定に当たる日と、その日を含めて当たる日が続く日数。
 * 範囲の外へ続く分も数える
 */
export const runLengthsOf = (
  schedule: Schedule,
  from: string,
  to: string,
): Map<string, number> => {
  const dates = datesOf(
    schedule,
    toIsoDate(toDateTime(from).minus({ days: RUN_MARGIN_DAYS })),
    toIsoDate(toDateTime(to).plus({ days: RUN_MARGIN_DAYS })),
  );
  const lengths = new Map<string, number>();
  for (const first of dates) {
    const before = toIsoDate(toDateTime(first).minus({ days: 1 }));
    if (dates.has(before)) continue;
    const run: string[] = [];
    for (
      let date = first;
      dates.has(date);
      date = toIsoDate(toDateTime(date).plus({ days: 1 }))
    ) {
      run.push(date);
    }
    for (const date of run) {
      if (from <= date && date <= to) lengths.set(date, run.length);
    }
  }
  return lengths;
};
