import assert from "node:assert";

import { DateTime } from "luxon";

import { type Schedule, datesOf } from "../utils/schedule.js";

/**
 * 先生の操作。member の `turn` 回目 (使った番を 0 から数える) の番をなしにする (スキップ)。
 * 番が来た日に効く。date は入れたときの日で、計算には使わない
 */
export type DaydutyOp = {
  date: string;
  kind: "skip";
  member: string;
  turn: number;
};

/** 決まり。当てはまる日は、member を選ばない。member が無ければ日直を置かない */
export type DaydutyRule = Schedule & { member?: string; summary?: string };

/** ある人の何回目の番か */
export type DaydutyTurn = { member: string; turn: number };

export type DaydutyDay = {
  date: string;
  members: string[];
  /** 日直を務めた人と、務めた番 */
  served: DaydutyTurn[];
  /** この日に番が来て、スキップでなしにした番 */
  skipped: DaydutyTurn[];
  /** この日に使った番の数が変わった人と、変わった後の値。まだ数がなかった人は最初の日に入る */
  turns: Record<string, number>;
};

const MEMBERS_PER_DAY = 1;

/**
 * YYYY-MM-DD にする。この計算が扱う日付は、確かめた日付から作ったものだけ
 */
export const isoDate = (date: DateTime): string => {
  const day = date.toISODate();
  assert(day !== null, `無効な日付です: ${date.invalidExplanation}`);
  return day;
};

/** 人ごとの、from から to までのうち選ばない日。クラス全体の決まりは キー undefined に入れる */
const blockedDates = (
  rules: readonly DaydutyRule[],
  from: string,
  to: string,
): Map<string | undefined, Set<string>> => {
  const blocked = new Map<string | undefined, Set<string>>();
  for (const rule of rules) {
    const dates = blocked.get(rule.member) ?? new Set();
    for (const date of datesOf(rule, from, to)) dates.add(date);
    blocked.set(rule.member, dates);
  }
  return blocked;
};

/**
 * 名簿にいて使った番の数がまだない人は、いる人の最大の数から始める
 */
export const fillTurns = (
  order: readonly string[],
  turns: Readonly<Record<string, number>>,
): Record<string, number> => {
  const known = order.filter((m) => m in turns).map((m) => turns[m]);
  const start = known.length ? Math.max(...known) : 0;
  return Object.fromEntries(order.map((m) => [m, turns[m] ?? start]));
};

/**
 * from から to までの日直を決める
 *
 * @param order 決めた順番に並んだ生徒 ID
 * @param turns from の前日を終えた時点の、各人の使った番の数
 */
export const computeDayduty = (input: {
  order: readonly string[];
  turns: Readonly<Record<string, number>>;
  from: string;
  to: string;
  ops: readonly DaydutyOp[];
  rules: readonly DaydutyRule[];
}): { days: DaydutyDay[]; turns: Record<string, number> } => {
  const { order, ops } = input;
  const blocked = blockedDates(input.rules, input.from, input.to);
  const turns = fillTurns(order, input.turns);
  const position = new Map(order.map((m, i) => [m, i]));
  const skips = new Set(
    ops
      .filter((op) => op.kind === "skip")
      .map((op) => `${op.member}|${op.turn}`),
  );
  // 使った番の少ない順、同じなら順番どおり
  const byTurn = (a: string, b: string) =>
    turns[a] - turns[b] ||
    (position.get(a) as number) - (position.get(b) as number);
  const raise = (member: string, value: number) => {
    if (value > turns[member]) turns[member] = value;
  };

  const days: DaydutyDay[] = [];
  let previous: Record<string, number | undefined> = { ...input.turns };
  const end = DateTime.fromISO(input.to, { zone: "utc" });
  for (
    let date = DateTime.fromISO(input.from, { zone: "utc" });
    date <= end;
    date = date.plus({ days: 1 })
  ) {
    const day = isoDate(date);
    // 日直のない日は誰も選ばないので、誰の番も使わない
    const noDuty = blocked.get(undefined)?.has(day) ?? false;

    const isBlocked = (member: string) =>
      blocked.get(member)?.has(day) ?? false;

    // 番の来た人を順に選ぶ。来た番がスキップされていれば、その番を使って次の人に回す
    const members: string[] = [];
    const served: DaydutyTurn[] = [];
    const skipped: DaydutyTurn[] = [];
    const available = noDuty ? [] : order.filter((m) => !isBlocked(m));
    while (members.length < MEMBERS_PER_DAY) {
      const next = available
        .filter((m) => !members.includes(m))
        .toSorted(byTurn)[0];
      if (next === undefined) break;
      if (skips.has(`${next}|${turns[next]}`)) {
        skipped.push({ member: next, turn: turns[next] });
        turns[next] += 1;
        continue;
      }
      members.push(next);
      served.push({ member: next, turn: turns[next] });
    }

    const last = served.at(-1);
    if (last !== undefined) {
      const lastTurn = last.turn;
      const lastPosition = position.get(last.member) as number;
      for (const m of members) turns[m] += 1;
      for (const m of order) {
        if (!isBlocked(m)) continue;
        const passedTurn =
          lastTurn + ((position.get(m) as number) < lastPosition ? 1 : 0);
        raise(m, passedTurn);
      }
    }

    const changed = Object.fromEntries(
      order.filter((m) => turns[m] !== previous[m]).map((m) => [m, turns[m]]),
    );
    previous = { ...turns };
    days.push({ date: day, members, served, skipped, turns: changed });
  }

  return { days, turns };
};
