import assert from "node:assert";

import { DateTime } from "luxon";

import { type Schedule, datesOf } from "../utils/schedule.js";

/**
 * ある人の何回目の番か (0 から数える)。紙の当番表の名札のように、番には場所と名札がある。
 * 入れ替えがなければ、member の turn 回目の番は、場所も名札も (turn, member)
 */
export type DaydutyTurn = { member: string; turn: number };

/**
 * 先生の操作。skip と swap の date は入れたときの日で、計算には使わない
 *
 * - skip: 名札 (member, turn) の番をなしにする。名札がどの場所にあっても、番が来た日に効く
 * - swap: 2つの場所 a、b の名札を入れ替える。前の日が変わって番がずれても、場所ごと全員と一緒にずれる
 * - add: 日直のない日の date に、その日だけ日直を置く。日付に効く
 */
export type DaydutyOp =
  | ({ date: string; kind: "skip" } & DaydutyTurn)
  | { date: string; kind: "swap"; a: DaydutyTurn; b: DaydutyTurn }
  | { date: string; kind: "add" };

/** 決まり。当てはまる日は、member を選ばない。member が無ければ日直を置かない */
export type DaydutyRule = Schedule & { member?: string; summary?: string };

export type DaydutyDay = {
  date: string;
  members: string[];
  /** 日直を務めた番の場所と名札 */
  served: { place: DaydutyTurn; tag: DaydutyTurn }[];
  /** この日に番が来て、スキップでなしにした番の場所と名札 */
  skipped: { place: DaydutyTurn; tag: DaydutyTurn }[];
  /**
   * この日に来た番を、場所の順に。日直をしない日 (unavailable) でなくなった番も入る。
   * 誰も務められない日は、全員の次の番が unavailable で入る。このときは番を使わず、次の日に残る
   */
  steps: DaydutyStep[];
  /** この日に使った番の数が変わった人と、変わった後の値。まだ数がなかった人は最初の日に入る */
  turns: Record<string, number>;
};

export type DaydutyStep = {
  place: DaydutyTurn;
  tag: DaydutyTurn;
  kind: "served" | "skipped" | "unavailable";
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

/** クラス全体の決まりで、日直を置かない日か */
export const isNoDutyDay = (
  rules: readonly DaydutyRule[],
  date: string,
): boolean =>
  rules.some(
    (rule) => rule.member === undefined && datesOf(rule, date, date).size > 0,
  );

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

export const turnKey = ({ member, turn }: DaydutyTurn) => `${turn}|${member}`;

/**
 * 当番表。入れ替えを順に当てて、人ごとに、持っている番 (場所と名札) を場所の順に並べる。
 * 名簿から抜けた人との入れ替えも外さない。外すと、残った人の使った番の数が指す番が変わり、
 * 帳簿と食い違う。抜けた人の名札が置かれた場所は、誰も務めない
 */
export const daydutyBoard = (
  order: readonly string[],
  ops: readonly DaydutyOp[],
) => {
  const position = new Map(order.map((m, i) => [m, i]));
  // 抜けた人の場所は、同じ周のいる人の後ろに、ID の順に置く
  const absent = [
    ...new Set(
      ops
        .flatMap((op) => (op.kind === "swap" ? [op.a.member, op.b.member] : []))
        .filter((m) => !position.has(m)),
    ),
  ].toSorted();
  for (const m of absent) position.set(m, position.size);
  /** 場所の前後。周 (turn) が先、同じ周なら順番どおり */
  const compare = (p: DaydutyTurn, q: DaydutyTurn) =>
    p.turn - q.turn ||
    (position.get(p.member) as number) - (position.get(q.member) as number);

  const places = new Map<string, DaydutyTurn>();
  const tagAt = new Map<string, DaydutyTurn>();
  const tagOf = (place: DaydutyTurn) => tagAt.get(turnKey(place)) ?? place;
  for (const op of ops) {
    if (op.kind !== "swap") continue;
    const ta = tagOf(op.a);
    const tb = tagOf(op.b);
    tagAt.set(turnKey(op.a), tb);
    tagAt.set(turnKey(op.b), ta);
    places.set(turnKey(op.a), op.a);
    places.set(turnKey(op.b), op.b);
  }

  // 人ごとの、ほかの場所から受け取った番と、手放した自分の場所
  const received = new Map<
    string,
    { place: DaydutyTurn; tag: DaydutyTurn }[]
  >();
  for (const [key, tag] of tagAt) {
    const place = places.get(key) as DaydutyTurn;
    received.set(tag.member, [
      ...(received.get(tag.member) ?? []),
      { place, tag },
    ]);
  }
  for (const list of received.values()) {
    list.sort((a, b) => compare(a.place, b.place));
  }

  // 入れ替えた場所より後ろは、自分の場所が順に並ぶだけ。その手前までを、人ごとに一度だけ並べておく
  const end = Math.max(-1, ...[...places.values()].map((p) => p.turn)) + 1;
  const held = new Map<string, { place: DaydutyTurn; tag: DaydutyTurn }[]>();
  const heldOf = (member: string) => {
    const cached = held.get(member);
    if (cached !== undefined) return cached;
    const own = Array.from({ length: end }, (_, turn) => ({ member, turn }))
      .filter((place) => !tagAt.has(turnKey(place)))
      .map((place) => ({ place, tag: place }));
    const list = [...own, ...(received.get(member) ?? [])].toSorted((a, b) =>
      compare(a.place, b.place),
    );
    held.set(member, list);
    return list;
  };

  /** member の n 回目 (0 から) の番 */
  const turnOf = (
    member: string,
    n: number,
  ): { place: DaydutyTurn; tag: DaydutyTurn } => {
    const list = heldOf(member);
    if (n < list.length) return list[n];
    const place = { member, turn: end + n - list.length };
    return { place, tag: place };
  };

  /** 場所の番を持つ人と、その人の何回目の番か */
  const indexOfPlace = (place: DaydutyTurn) => {
    const member = tagOf(place).member;
    const list = heldOf(member);
    const n = list.findIndex((t) => turnKey(t.place) === turnKey(place));
    return {
      member,
      n: n !== -1 ? n : list.length + place.turn - end,
    };
  };

  /** 名札が今ある場所 */
  const placeOfTag = (tag: DaydutyTurn): DaydutyTurn => {
    for (const [key, t] of tagAt) {
      if (turnKey(t) === turnKey(tag)) return places.get(key) as DaydutyTurn;
    }
    return tag;
  };

  return { compare, turnOf, placeOfTag, indexOfPlace };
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
  const { compare, turnOf } = daydutyBoard(order, ops);
  const skips = new Set(
    ops.flatMap((op) => (op.kind === "skip" ? [turnKey(op)] : [])),
  );
  const added = new Set(
    ops.flatMap((op) => (op.kind === "add" ? [op.date] : [])),
  );
  const next = (member: string) => turnOf(member, turns[member]);
  // 次の番の場所の早い順
  const byPlace = (a: string, b: string) =>
    compare(next(a).place, next(b).place);

  const days: DaydutyDay[] = [];
  let previous: Record<string, number | undefined> = { ...input.turns };
  const end = DateTime.fromISO(input.to, { zone: "utc" });
  for (
    let date = DateTime.fromISO(input.from, { zone: "utc" });
    date <= end;
    date = date.plus({ days: 1 })
  ) {
    const day = isoDate(date);
    // 日直のない日は誰も選ばないので、誰の番も使わない。先生が日直を置いた日は除く
    const noDuty =
      (blocked.get(undefined)?.has(day) ?? false) && !added.has(day);

    const isBlocked = (member: string) =>
      blocked.get(member)?.has(day) ?? false;

    // 番の来た人を順に選ぶ。来た番がスキップされていれば、その番を使って次の人に回す
    const members: string[] = [];
    const served: DaydutyDay["served"] = [];
    const skipped: DaydutyDay["skipped"] = [];
    const available = noDuty ? [] : order.filter((m) => !isBlocked(m));
    while (members.length < MEMBERS_PER_DAY) {
      const member = available
        .filter((m) => !members.includes(m))
        .toSorted(byPlace)[0];
      if (member === undefined) break;
      const turn = next(member);
      turns[member] += 1;
      if (skips.has(turnKey(turn.tag))) {
        skipped.push(turn);
        continue;
      }
      members.push(member);
      served.push(turn);
    }

    // できない日の人は、番の来た場所を過ぎた分の番がなくなる
    const last = served.at(-1);
    const unavailable: DaydutyDay["served"] = [];
    if (last !== undefined) {
      for (const m of order) {
        if (!isBlocked(m)) continue;
        while (compare(next(m).place, last.place) < 0) {
          unavailable.push(next(m));
          turns[m] += 1;
        }
      }
    } else if (!noDuty) {
      unavailable.push(...order.map(next));
    }
    const steps: DaydutyStep[] = [
      ...served.map((t) => ({ ...t, kind: "served" as const })),
      ...skipped.map((t) => ({ ...t, kind: "skipped" as const })),
      ...unavailable.map((t) => ({ ...t, kind: "unavailable" as const })),
    ].toSorted((a, b) => compare(a.place, b.place));

    const changed = Object.fromEntries(
      order.filter((m) => turns[m] !== previous[m]).map((m) => [m, turns[m]]),
    );
    previous = { ...turns };
    days.push({
      date: day,
      members,
      served,
      skipped,
      steps,
      turns: changed,
    });
  }

  return { days, turns };
};
