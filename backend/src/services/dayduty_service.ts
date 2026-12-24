import { FieldValue } from "firebase-admin/firestore";
import type {
  DocumentData,
  DocumentReference,
  DocumentSnapshot,
  Query,
  QueryDocumentSnapshot,
  QuerySnapshot,
  Timestamp,
  Transaction,
} from "firebase-admin/firestore";
import { DateTime } from "luxon";

import { firestore } from "../clients/firebase.js";
import { AppConfig } from "../config/app_config.js";
import { collection, type Doc } from "../firestore/collection.js";
import { classmates, dayduty_rules } from "../firestore/schema.js";
import { DAYDUTY_DAYS_AHEAD_MAX } from "../resources/v1/dayduty.js";
import { runLengthsOf } from "../utils/schedule.js";
import {
  computeDayduty,
  type DaydutyDay,
  daydutyBoard,
  type DaydutyOp,
  type DaydutyRule,
  type DaydutyTurn,
  fillTurns,
  isNoDutyDay,
  isoDate,
  turnKey,
} from "./dayduty_calc.js";
import { isEnrolled } from "./member_service.js";

export type DaydutyMember = { id: string; name: string };

/** 生徒がないなど、日直を決められないグループ */
export class DaydutyNotConfiguredError extends Error {}
export class GroupNotFoundError extends Error {}
export type DaydutyOfDay = { date: string; members: DaydutyMember[] };

type Turns = Record<string, number>;

type Reader = {
  doc: (ref: DocumentReference) => Promise<DocumentSnapshot>;
  query: <T extends DocumentData>(query: Query<T>) => Promise<QuerySnapshot<T>>;
};

export const transactionReader = (tx: Transaction): Reader => ({
  doc: (ref) => tx.get(ref),
  query: (query) => tx.get(query),
});

const groupRef = (groupId: string) =>
  firestore.collection("groups").doc(groupId);

const daysAfter = (date: string, days: number) =>
  isoDate(DateTime.fromISO(date, { zone: "utc" }).plus({ days }));

/**
 * 日直を回す順番。帳簿を書く側と読む側で同じ順番を使うよう、ここだけで作る。今は名簿の生徒を出席番号順に並べる
 */
export const loadOrder = async (
  groupId: string,
  read: Reader,
): Promise<DaydutyMember[]> => {
  // role でも絞ると (group_id, role, stuNo) の複合インデックスが要る。
  // (group_id, stuNo) はあるので、それで読んで先生は後で外す
  const snapshot = await read.query(
    collection(classmates).where("group_id", "==", groupId).orderBy("stuNo"),
  );
  return snapshot.docs.filter(isEnrolled).flatMap((doc) => {
    const data = doc.data();
    return data.role === "student" && "stuNo" in data
      ? [{ id: doc.id, name: data.name }]
      : [];
  });
};

type DaydutyRecord = {
  id: string;
  /** 作った順に並べる値。Timestamp の valueOf は、文字列の大小が時刻の前後になる */
  createdAt: string;
  ops: DaydutyOp[];
};

const createdOrder = (a: DaydutyRecord, b: DaydutyRecord) =>
  a.createdAt < b.createdAt
    ? -1
    : a.createdAt > b.createdAt
      ? 1
      : a.id < b.id
        ? -1
        : a.id > b.id
          ? 1
          : 0;

/**
 * 日直に加えた変更を、加えた順に並べる。同じ場所を続けて入れ替えると結果が順番で変わるので、
 * 計算には必ずこの順で渡す
 */
export const recordsInOrder = (
  docs: readonly QueryDocumentSnapshot[],
): DaydutyRecord[] =>
  docs
    .map((doc) => ({
      id: doc.id,
      createdAt:
        (doc.get("created_at") as Timestamp | undefined)?.valueOf() ?? "",
      ops: (doc.get("ops") ?? []) as DaydutyOp[],
    }))
    .toSorted(createdOrder);

export const rulesOf = (groupId: string) =>
  collection(dayduty_rules, { groupId });

/** 有効な決まり */
export const enabledRules = (
  docs: readonly QueryDocumentSnapshot<Doc<typeof dayduty_rules>>[],
): (DaydutyRule & { id: string })[] =>
  docs
    .map((doc) => ({ ...doc.data(), id: doc.id }))
    .filter(({ enabled }) => enabled !== false);

/**
 * 計算に使うものをまとめて読む
 */
const loadInputs = async (
  groupId: string,
  from: string,
  to: string,
  read: Reader,
) => {
  const group = groupRef(groupId);
  const [groupSnapshot, order, last, records, rules, finalized] =
    await Promise.all([
      read.doc(group),
      loadOrder(groupId, read),
      read.query(
        group.collection("dayduty_days").orderBy("date", "desc").limit(1),
      ),
      read.query(group.collection("dayduty_records")),
      read.query(rulesOf(groupId)),
      // 最後の帳簿の日付を待ってから読むと、1往復増える。帳簿の無い範囲は空で返る
      read.query(
        group
          .collection("dayduty_days")
          .where("date", ">=", from)
          .where("date", "<=", to),
      ),
    ]);
  if (!groupSnapshot.exists) {
    throw new GroupNotFoundError(`group ${groupId} does not exist`);
  }

  return {
    order,
    lastFinalized: last.docs[0]?.get("date") as string | undefined,
    records: recordsInOrder(records.docs),
    rules: enabledRules(rules.docs),
    finalized: finalized.docs.map((doc) => ({
      date: doc.get("date") as string,
      members: doc.get("members") as string[],
    })),
  };
};

type Inputs = Awaited<ReturnType<typeof loadInputs>>;

const loadTurns = async (groupId: string, read: Reader): Promise<Turns> => {
  const snapshot = await read.query(
    groupRef(groupId).collection("dayduty_members"),
  );
  return Object.fromEntries(
    snapshot.docs.map((doc) => [doc.id, doc.get("turns") as number]),
  );
};

const todayOf = () => isoDate(DateTime.now().setZone(AppConfig.TIMEZONE));

/**
 * 帳簿の続きから数え始める日と、その前日を終えた時点の使った番の数。帳簿がまだないグループは、
 * 今日から全員 0 回で数える。from から数えると、同じ日でも読む範囲によって日直が変わる
 */
const loadStart = async (
  groupId: string,
  lastFinalized: string | undefined,
  read: Reader,
): Promise<{ from: string; turns: Turns }> =>
  lastFinalized === undefined
    ? { from: todayOf(), turns: {} }
    : {
        from: daysAfter(lastFinalized, 1),
        turns: await loadTurns(groupId, read),
      };

/** 帳簿の続きを数える。帳簿に書いた日は変えられない */
type Plan = {
  inputs: Inputs;
  start: { from: string; turns: Turns };
  /** 変えられる最初の日。今日より前と、帳簿に書いた日は変えられない */
  editableFrom: string;
};

const loadPlan = async (
  groupId: string,
  from: string,
  to: string,
  read: Reader,
): Promise<Plan> => {
  const inputs = await loadInputs(groupId, from, to, read);
  const start = await loadStart(groupId, inputs.lastFinalized, read);
  const today = todayOf();
  return {
    inputs,
    start,
    editableFrom: start.from > today ? start.from : today,
  };
};

const opsOf = (records: readonly DaydutyRecord[]) =>
  records.flatMap((record) => record.ops);

type ComputedDay = Pick<
  DaydutyDay,
  "members" | "served" | "skipped" | "steps"
> & {
  /** その日の前日を終えた時点の、使った番の数 */
  turnsBefore: Turns;
};

/** 数え始めの日から until までを数える。日ごとの日直と、務めた番・スキップでなしにした番を返す */
const computeFrom = (
  plan: Plan,
  until: string,
  ops: readonly DaydutyOp[],
): Map<string, ComputedDay> => {
  const order = plan.inputs.order.map((m) => m.id);
  const result = new Map<string, ComputedDay>();
  if (until < plan.start.from) return result;

  const { days } = computeDayduty({
    order,
    turns: plan.start.turns,
    from: plan.start.from,
    to: until,
    ops,
    rules: plan.inputs.rules,
  });
  let turns = plan.start.turns;
  for (const day of days) {
    result.set(day.date, {
      members: day.members,
      served: day.served,
      skipped: day.skipped,
      steps: day.steps,
      turnsBefore: turns,
    });
    turns = { ...turns, ...day.turns };
  }
  return result;
};

/** 帳簿に書いた日は書いたとおりに、その先は数えた日直を、from から to まで1日ずつ並べる */
const membersOfRange = (
  plan: Plan,
  from: string,
  to: string,
  computed: ReadonlyMap<string, { members: string[] }>,
): Map<string, string[]> => {
  const finalized = new Map(
    plan.inputs.finalized.map((day) => [day.date, day.members]),
  );
  const members = new Map<string, string[]>();
  for (let date = from; date <= to; date = daysAfter(date, 1)) {
    members.set(date, finalized.get(date) ?? computed.get(date)?.members ?? []);
  }
  return members;
};

/** date に務める番 (名札 tag) をスキップする操作 */
const skipOp = (date: string, tag: DaydutyTurn): DaydutyOp => ({
  date,
  kind: "skip",
  member: tag.member,
  turn: tag.turn,
});

/** 変えられる最後の日 */
const lastEditable = () =>
  isoDate(
    DateTime.fromISO(todayOf(), { zone: "utc" }).plus({
      days: DAYDUTY_DAYS_AHEAD_MAX,
    }),
  );

/**
 * 変更が、変えられる日より前にもう効いたか。スキップした名札や入れ替えた場所の番が、帳簿に書いた日か
 * 今日より前の日にもう来ていれば効いた
 */
const passedChecker = (plan: Plan): ((record: DaydutyRecord) => boolean) => {
  const order = plan.inputs.order.map((m) => m.id);
  const ops = opsOf(plan.inputs.records);
  const { placeOfTag, indexOfPlace } = daydutyBoard(order, ops);
  // 帳簿に書いた日までに来た番は、その番を持つ人の使った番の数より前にある
  const turns = fillTurns(order, plan.start.turns);
  const finalized = (place: DaydutyTurn) => {
    const { member, n } = indexOfPlace(place);
    return member in turns && n < turns[member];
  };
  // 帳簿の後の、今日より前の日 (確定がまだの日) に来た番
  const days =
    plan.editableFrom > plan.start.from
      ? computeDayduty({
          order,
          turns: plan.start.turns,
          from: plan.start.from,
          to: daysAfter(plan.editableFrom, -1),
          ops,
          rules: plan.inputs.rules,
        }).days
      : [];
  const came = new Set(
    days
      .flatMap((day) => [...day.served, ...day.skipped])
      .map((t) => turnKey(t.place)),
  );
  const passed = (place: DaydutyTurn) =>
    came.has(turnKey(place)) || finalized(place);
  return (record) =>
    record.ops.some((op) =>
      op.kind === "skip"
        ? passed(placeOfTag(op))
        : op.kind === "swap"
          ? passed(op.a) || passed(op.b)
          : op.date < plan.editableFrom,
    );
};

/**
 * from から to まで (YYYY-MM-DD、どちらも含む) の日直
 *
 * 帳簿に書いた日は書いてあるとおりに返し、その先は最後の帳簿から今の名簿で続きを数える。
 * 帳簿がまだないグループは、今日から全員 0 回で数える。初めての確定も、確定する日から全員 0 回で
 * 数えるので、確定した後も同じ結果になる。最初の帳簿 (帳簿がなければ今日) より前の日は空。何も書かない
 */
export const getDayduty = async (
  groupId: string,
  from: string,
  to: string,
): Promise<DaydutyOfDay[]> =>
  // 確定ジョブが最後の確定日と使った番の数を一緒に書き換えるので、同じ時点のものを読む
  firestore.runTransaction(
    async (tx) => {
      const plan = await loadPlan(groupId, from, to, transactionReader(tx));
      const computed = computeFrom(plan, to, opsOf(plan.inputs.records));
      const names = new Map(plan.inputs.order.map((m) => [m.id, m.name]));
      return [...membersOfRange(plan, from, to, computed)].map(
        ([date, ids]) => ({ date, members: named(ids, names) }),
      );
    },
    { readOnly: true },
  );

const named = (
  ids: readonly string[],
  names: ReadonlyMap<string, string>,
): DaydutyMember[] =>
  ids.flatMap((id) => {
    const name = names.get(id);
    return name === undefined ? [] : [{ id, name }];
  });

/** その日に起きたことの1つ。result はそれを受けて番が回った人 */
export type DaydutyEvent = {
  kind: "add" | "skip" | "swap" | "unavailable" | "no_duty";
  /** skip と unavailable はその人、swap は入れ替えた2人 (順番の順) */
  members: DaydutyMember[];
  result?: DaydutyMember;
  /** unavailable と no_duty の、当てはまった決まり */
  rule?: { id: string; summary?: string };
  /** add、skip、swap の、取り消せる変更の記録。過ぎた日にもう効いていれば無い */
  record_id?: string;
};

export type DaydutyDayDetail = {
  date: string;
  editable: boolean;
  members: (DaydutyMember & {
    if_skipped?: DaydutyMember;
    if_unavailable?: DaydutyMember;
  })[];
  events: DaydutyEvent[];
  /** 日直のない日に日直を置いたときの日直。変えられる日直のない日だけ */
  if_added?: DaydutyMember;
};

/**
 * 入れ替えを、入れ替えた場所ごとに加えた順に並べる。同じ場所を続けて入れ替えると持ち主が変わるので、
 * 入れ替えた2人 (members) と、その場所を手放した人 (before) は、その入れ替えを加えた時点の人にする
 */
const swapsByPlace = (records: readonly DaydutyRecord[]) => {
  const holders = new Map<string, string>();
  const holderOf = (place: DaydutyTurn) =>
    holders.get(turnKey(place)) ?? place.member;
  const swaps = new Map<
    string,
    {
      op: DaydutyOp;
      record: DaydutyRecord;
      members: string[];
      before: string;
    }[]
  >();
  for (const record of records) {
    for (const op of record.ops) {
      if (op.kind !== "swap") continue;
      const members = [holderOf(op.a), holderOf(op.b)];
      for (const [i, place] of [op.a, op.b].entries()) {
        const key = turnKey(place);
        swaps.set(key, [
          ...(swaps.get(key) ?? []),
          { op, record, members, before: members[i] },
        ]);
        holders.set(key, members[1 - i]);
      }
    }
  }
  return swaps;
};

type AppliedRule = {
  rule: Inputs["rules"][number];
  /** その日を含めて、この決まりが続く日数 */
  length: number;
};

/**
 * from から to までの日に当てはまる決まりを引く。重なる日は、短い決まり (土日など) より長く続く決まり
 * (夏休みなど) のほうがその日の理由として通じるので、長く続くほうにする
 */
const ruleFinder = (rules: Inputs["rules"], from: string, to: string) => {
  const lengths = rules.map((rule) => ({
    rule,
    lengths: runLengthsOf(rule, from, to),
  }));
  return (member: string | undefined, date: string): AppliedRule | undefined =>
    lengths
      .filter(({ rule }) => rule.member === member)
      .flatMap(({ rule, lengths }) => {
        const length = lengths.get(date);
        return length === undefined ? [] : [{ rule, length }];
      })
      .toSorted((a, b) => b.length - a.length)[0];
};

/**
 * その日に起きたことを、番が来た場所の順に並べる。入れ替えは、入れ替えた場所に番が来たときに、加えた順に出す。
 * 両方の場所の番が同じ日に来ても1回だけ出す
 */
const eventsOf = (
  plan: Plan,
  date: string,
  day: ComputedDay,
  named: (id: string) => DaydutyMember | undefined,
  isPassed: (record: DaydutyRecord) => boolean,
  swaps: ReturnType<typeof swapsByPlace>,
  findRule: ReturnType<typeof ruleFinder>,
): DaydutyEvent[] => {
  const { records, rules, order } = plan.inputs;
  const position = new Map(order.map((m, i) => [m.id, i]));
  const byPosition = (a: string, b: string) =>
    (position.get(a) ?? Infinity) - (position.get(b) ?? Infinity);
  const latest = (applies: (op: DaydutyOp) => boolean) =>
    records
      .filter((record) => record.ops.some(applies) && !isPassed(record))
      .at(-1)?.id;
  const ruleOf = (member: string | undefined) => {
    const rule = findRule(member, date)?.rule;
    return rule && { id: rule.id, summary: rule.summary };
  };
  const people = (...ids: string[]) => ids.flatMap((id) => named(id) ?? []);

  // 日直のない日は、まず決まりを出す。日直を置いた日は、続けて置いたことと、その日に来た番を出す
  const noDuty = isNoDutyDay(rules, date);
  const added =
    noDuty &&
    opsOf(records).some((op) => op.kind === "add" && op.date === date);
  const rule = noDuty
    ? [{ kind: "no_duty" as const, members: [], rule: ruleOf(undefined) }]
    : [];
  if (noDuty && !added) return rule;

  // 出来事と、それぞれの番が回った先の人 (次の出来事の人、最後は日直)
  const events: { event: DaydutyEvent; next: string }[] = [];
  if (added) {
    events.push({
      event: {
        kind: "add",
        members: [],
        record_id: latest((op) => op.kind === "add" && op.date === date),
      },
      next: "",
    });
  }
  const shownSwaps = new Set<DaydutyOp>();
  for (const step of day.steps) {
    const { place, tag } = step;
    for (const swap of swaps.get(turnKey(place)) ?? []) {
      if (shownSwaps.has(swap.op)) continue;
      shownSwaps.add(swap.op);
      events.push({
        event: {
          kind: "swap",
          members: people(...swap.members.toSorted(byPosition)),
          record_id: isPassed(swap.record) ? undefined : swap.record.id,
        },
        next: swap.before,
      });
    }
    if (step.kind === "skipped") {
      events.push({
        event: {
          kind: "skip",
          members: people(tag.member),
          record_id: latest(
            (op) => op.kind === "skip" && turnKey(op) === turnKey(tag),
          ),
        },
        next: tag.member,
      });
    }
    if (step.kind === "unavailable") {
      events.push({
        event: {
          kind: "unavailable",
          members: people(tag.member),
          rule: ruleOf(tag.member),
        },
        next: tag.member,
      });
    }
  }

  // 番が回った先は、次の出来事の人。最後の出来事は、その日の日直
  return [
    ...rule,
    ...events.map(({ event }, i) => {
      const next = events[i + 1]?.next ?? day.members[0];
      const result = next === undefined ? undefined : named(next);
      return result === undefined ? event : { ...event, result };
    }),
  ];
};

/**
 * 日直に、その日に起きたことと、先生が変えられる日には変えた後の日直を足す
 */
const detailsOf = (
  plan: Plan,
  members: ReadonlyMap<string, string[]>,
  computed: ReadonlyMap<string, ComputedDay>,
  findRule: ReturnType<typeof ruleFinder>,
): DaydutyDayDetail[] => {
  const { records, rules, order } = plan.inputs;
  const ops = opsOf(records);
  const names = new Map(order.map((m) => [m.id, m.name]));
  const one = (id: string) => named([id], names)[0];
  const isPassed = passedChecker(plan);
  const swaps = swapsByPlace(records);
  // その日に op を足したとき、または rule を足したときの、その日の日直。
  // 足しても前の日までの日直は変わらないので、その日だけを数える
  const memberIf = (
    date: string,
    { turnsBefore }: ComputedDay,
    change: { op: DaydutyOp } | { rule: DaydutyRule },
  ) => {
    const { days } = computeDayduty({
      order: order.map((m) => m.id),
      turns: turnsBefore,
      from: date,
      to: date,
      ops: "op" in change ? [...ops, change.op] : ops,
      rules: "rule" in change ? [...rules, change.rule] : rules,
    });
    const id = days[0].members[0];
    return id === undefined ? undefined : one(id);
  };

  return [...members].map(([date, ids]): DaydutyDayDetail => {
    const day = computed.get(date);
    if (day === undefined) {
      return { date, editable: false, members: named(ids, names), events: [] };
    }
    const events = eventsOf(plan, date, day, one, isPassed, swaps, findRule);
    if (date < plan.editableFrom) {
      return { date, editable: false, members: named(ids, names), events };
    }

    const tagOf = new Map(day.served.map((t) => [t.tag.member, t.tag]));
    const withIfs = named(ids, names).map((member) => {
      const ifSkipped = memberIf(date, day, {
        op: skipOp(date, tagOf.get(member.id) as DaydutyTurn),
      });
      // その日だけの日直をしない日。ほかにいなければ、スキップと違って同じ人に戻らない
      const ifUnavailable = memberIf(date, day, {
        rule: {
          member: member.id,
          start: { date },
          end: { date: daysAfter(date, 1) },
        },
      });
      return {
        ...member,
        ...(ifSkipped && { if_skipped: ifSkipped }),
        ...(ifUnavailable && { if_unavailable: ifUnavailable }),
      };
    });
    const addable =
      isNoDutyDay(rules, date) &&
      !ops.some((op) => op.kind === "add" && op.date === date);
    const ifAdded = addable
      ? memberIf(date, day, { op: { date, kind: "add" } })
      : undefined;
    return {
      date,
      editable: true,
      members: withIfs,
      events,
      ...(ifAdded && { if_added: ifAdded }),
    };
  });
};

/** from から to までの日直を、1日ずつ */
export const getDaydutyDetails = async (
  groupId: string,
  from: string,
  to: string,
): Promise<DaydutyDayDetail[]> =>
  firestore.runTransaction(
    async (tx) => {
      const plan = await loadPlan(groupId, from, to, transactionReader(tx));
      const computed = computeFrom(plan, to, opsOf(plan.inputs.records));
      return detailsOf(
        plan,
        membersOfRange(plan, from, to, computed),
        computed,
        ruleFinder(plan.inputs.rules, from, to),
      );
    },
    { readOnly: true },
  );

/** 日直のない日の決まりがこの日数以上続けば、当たる日を予定の1行に折り畳む */
const FOLDED_RULE_DAYS_MIN = 7;

/** 予定の1行。ふつうは1日分で、長く続く日直のない日の決まりに当たる日は、決まりごとに1行 */
export type DaydutyScheduleRow = {
  days: DaydutyDayDetail[];
  /** 数えられる最後の日まで日直のない日が続いていて、終わりが分からない */
  open_ended: boolean;
};

/**
 * 日付を行に分ける。続く日直のない日が同じ決まりで折り畳まれるなら1行にし、折り畳む決まりに当たる日を除いて
 * count 日分になるまで。当たる日は日直を追加しても数えない。数えると、追加するたびに先の日が予定から消える。
 * foldedBy は、その日を折り畳む決まりの ID
 */
const rowsOf = (
  dates: string[],
  foldedBy: (date: string) => string | undefined,
  hasDuty: (date: string) => boolean,
  count: number,
): string[][] => {
  const rows: string[][] = [];
  let counted = 0;
  let previous: string | undefined;
  for (const date of dates) {
    const rule = foldedBy(date);
    const folded = hasDuty(date) ? undefined : rule;
    if (folded !== undefined && folded === previous) {
      rows.at(-1)?.push(date);
      continue;
    }
    if (counted === count) break;
    rows.push([date]);
    previous = folded;
    if (rule === undefined) counted++;
  }
  return rows;
};

/**
 * 今日からの日直の予定。長く続く日直のない日の決まりを1行に折り畳み、それに当たる日を除いて count 日分を返す。
 * 変えられる最後の日まで数えてもそろわなければ、そこまでを返す
 */
export const getDaydutySchedule = async (
  groupId: string,
  count: number,
): Promise<DaydutyScheduleRow[]> =>
  firestore.runTransaction(
    async (tx) => {
      const from = todayOf();
      const to = lastEditable();
      const plan = await loadPlan(groupId, from, to, transactionReader(tx));
      const computed = computeFrom(plan, to, opsOf(plan.inputs.records));
      const members = membersOfRange(plan, from, to, computed);
      const findRule = ruleFinder(plan.inputs.rules, from, to);
      const rows = rowsOf(
        [...members.keys()],
        (date) => {
          const found = findRule(undefined, date);
          if (found && found.length >= FOLDED_RULE_DAYS_MIN) {
            return found.rule.id;
          }
        },
        (date) => members.get(date)?.length !== 0,
        count,
      );
      const details = new Map(
        detailsOf(
          plan,
          new Map(rows.flat().map((date) => [date, members.get(date) ?? []])),
          computed,
          findRule,
        ).map((day) => [day.date, day]),
      );
      return rows.map((dates) => ({
        days: dates.map((date) => details.get(date) as DaydutyDayDetail),
        open_ended: dates.length > 1 && dates.at(-1) === to,
      }));
    },
    { readOnly: true },
  );

/** 変えられない日の日直を変えようとした */
export class DaydutyNotEditableError extends Error {}
/** その日の日直でない人を飛ばそうとした。読んだ後に日直が変わった */
export class DaydutyMemberMismatchError extends Error {}
export class DaydutyRecordNotFoundError extends Error {}
/** 入れ替えると、どちらかがその人の日直をしない日に当たる */
export class DaydutySwapBlockedError extends Error {}
/** 日直を置こうとした日が、日直のない日でないか、もう日直を置いている。読んだ後に変わった */
export class DaydutyNotNoDutyDayError extends Error {}

/**
 * date の日直のうち member の番を飛ばす。記録の ID を返す
 */
export const skipDayduty = async (
  groupId: string,
  input: { date: string; member: string; createdBy: string },
): Promise<string> =>
  firestore.runTransaction(async (tx) => {
    const { date, member } = input;
    const plan = await loadPlan(groupId, date, date, transactionReader(tx));
    if (date < plan.editableFrom || date > lastEditable()) {
      throw new DaydutyNotEditableError(`${date} は変えられません`);
    }
    const day = computeFrom(plan, date, opsOf(plan.inputs.records)).get(date);
    const tag = day?.served.find((t) => t.tag.member === member)?.tag;
    if (tag === undefined) {
      throw new DaydutyMemberMismatchError(
        `${member} は ${date} の日直ではありません`,
      );
    }

    const ref = groupRef(groupId).collection("dayduty_records").doc();
    tx.create(ref, {
      created_by: input.createdBy,
      created_at: FieldValue.serverTimestamp(),
      ops: [skipOp(date, tag)],
    });
    return ref.id;
  });

/**
 * date の member の番と、withDate の withMember の番を入れ替える。紙の当番表で2人の名札を入れ替えるのと同じで、
 * 前の日が変わって番がずれても、入れ替えた並びのまま全員と一緒にずれる。記録の ID を返す
 */
export const swapDayduty = async (
  groupId: string,
  input: {
    date: string;
    member: string;
    withDate: string;
    withMember: string;
    createdBy: string;
  },
): Promise<string> =>
  firestore.runTransaction(async (tx) => {
    const { date, member, withDate, withMember } = input;
    const [first, last] = [date, withDate].toSorted();
    const plan = await loadPlan(groupId, first, last, transactionReader(tx));
    if (
      first < plan.editableFrom ||
      last > lastEditable() ||
      date === withDate
    ) {
      throw new DaydutyNotEditableError(
        `${date} と ${withDate} は入れ替えられません`,
      );
    }
    const computed = computeFrom(plan, last, opsOf(plan.inputs.records));
    const placeOf = (day: string, m: string) =>
      computed.get(day)?.served.find((t) => t.tag.member === m)?.place;
    const a = placeOf(date, member);
    const b = placeOf(withDate, withMember);
    if (a === undefined || b === undefined) {
      throw new DaydutyMemberMismatchError(
        `${member} は ${date} の、${withMember} は ${withDate} の日直ではありません`,
      );
    }

    // 入れ替えた先がその人の日直をしない日だと、番がなくなって全員がずれる。入れ替えでは起こさない
    const op: DaydutyOp = { date, kind: "swap", a, b };
    const swapped = computeFrom(plan, last, [
      ...opsOf(plan.inputs.records),
      op,
    ]);
    if (
      !swapped.get(date)?.members.includes(withMember) ||
      !swapped.get(withDate)?.members.includes(member)
    ) {
      throw new DaydutySwapBlockedError(
        `${member} と ${withMember} を入れ替えると、日直をしない日に当たります`,
      );
    }

    const ref = groupRef(groupId).collection("dayduty_records").doc();
    tx.create(ref, {
      created_by: input.createdBy,
      created_at: FieldValue.serverTimestamp(),
      ops: [op],
    });
    return ref.id;
  });

/**
 * 日直のない日の date に、その日だけ日直を置く。記録の ID を返す
 */
export const addDayduty = async (
  groupId: string,
  input: { date: string; createdBy: string },
): Promise<string> =>
  firestore.runTransaction(async (tx) => {
    const { date } = input;
    const plan = await loadPlan(groupId, date, date, transactionReader(tx));
    if (date < plan.editableFrom || date > lastEditable()) {
      throw new DaydutyNotEditableError(`${date} は変えられません`);
    }
    const added = opsOf(plan.inputs.records).some(
      (op) => op.kind === "add" && op.date === date,
    );
    if (added || !isNoDutyDay(plan.inputs.rules, date)) {
      throw new DaydutyNotNoDutyDayError(
        `${date} は日直のない日ではありません`,
      );
    }

    const ref = groupRef(groupId).collection("dayduty_records").doc();
    tx.create(ref, {
      created_by: input.createdBy,
      created_at: FieldValue.serverTimestamp(),
      ops: [{ date, kind: "add" } satisfies DaydutyOp],
    });
    return ref.id;
  });

/**
 * 先生が加えた変更を取り消す。入れた順に関係なく取り消せる。スキップした番が、過ぎた日や確定した日に
 * もう来ていれば取り消せない
 */
export const deleteDaydutyRecord = async (
  groupId: string,
  recordId: string,
): Promise<void> =>
  firestore.runTransaction(async (tx) => {
    const today = todayOf();
    const plan = await loadPlan(groupId, today, today, transactionReader(tx));
    const { records } = plan.inputs;
    const record = records.find((r) => r.id === recordId);
    if (record === undefined) {
      throw new DaydutyRecordNotFoundError(`record ${recordId} does not exist`);
    }
    if (passedChecker(plan)(record)) {
      throw new DaydutyNotEditableError(`record ${recordId} は取り消せません`);
    }
    tx.delete(groupRef(groupId).collection("dayduty_records").doc(recordId));
  });

/**
 * その日の日直。画面と通知はこれだけを読む。日直がいなければ空
 */
export const getDaydutyOfDay = async (
  groupId: string,
  date: DateTime<true>,
): Promise<DaydutyMember[]> => {
  const day = isoDate(date.setZone(AppConfig.TIMEZONE));
  const [{ members }] = await getDayduty(groupId, day, day);
  return members;
};
