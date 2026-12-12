import { FieldValue } from "firebase-admin/firestore";
import type {
  DocumentData,
  DocumentReference,
  DocumentSnapshot,
  Query,
  QuerySnapshot,
  Timestamp,
  Transaction,
} from "firebase-admin/firestore";
import { DateTime } from "luxon";

import { firestore } from "../clients/firebase.js";
import { AppConfig } from "../config/app_config.js";
import { collection } from "../firestore/collection.js";
import { classmates } from "../firestore/schema.js";
import { DAYDUTY_DAYS_AHEAD_MAX } from "../resources/v1/dayduty.js";
import {
  computeDayduty,
  type DaydutyOp,
  type DaydutyRule,
  fillTurns,
  isoDate,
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
      read.query(group.collection("dayduty_rules")),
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
    records: records.docs.map((doc): DaydutyRecord => ({
      id: doc.id,
      createdAt:
        (doc.get("created_at") as Timestamp | undefined)?.valueOf() ?? "",
      ops: (doc.get("ops") ?? []) as DaydutyOp[],
    })),
    rules: rules.docs.map((doc) => doc.data() as DaydutyRule),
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

/** 数え始めの日から until までを数える。日ごとの日直と、その日を始める時点の使った番の数を返す */
const computeFrom = (
  plan: Plan,
  until: string,
  ops: readonly DaydutyOp[],
): Map<string, { members: string[]; turnsBefore: Turns }> => {
  const order = plan.inputs.order.map((m) => m.id);
  const result = new Map<string, { members: string[]; turnsBefore: Turns }>();
  if (until < plan.start.from) return result;

  const { days } = computeDayduty({
    order,
    turns: plan.start.turns,
    from: plan.start.from,
    to: until,
    ops,
    rules: plan.inputs.rules,
  });
  const turns = fillTurns(order, plan.start.turns);
  for (const day of days) {
    result.set(day.date, { members: day.members, turnsBefore: { ...turns } });
    Object.assign(turns, day.turns);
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

/**
 * その日を飛ばす操作。turn は、その人がその日に使う番。同じ日にもう飛ばしていれば、その次の番
 */
const skipOp = (
  date: string,
  member: string,
  turnsBefore: Turns,
  ops: readonly DaydutyOp[],
): DaydutyOp => ({
  date,
  kind: "skip",
  member,
  turn: Math.max(
    turnsBefore[member],
    ...ops
      .filter((op) => op.date === date && op.member === member)
      .map((op) => op.turn + 1),
  ),
});

/** date にその人の番を飛ばしたら、次に務める日。今日から上限の日までに来なければ null */
const nextDateIfSkipped = (
  plan: Plan,
  date: string,
  member: string,
  turnsBefore: Turns,
): string | null => {
  const last = isoDate(
    DateTime.fromISO(todayOf(), { zone: "utc" }).plus({
      days: DAYDUTY_DAYS_AHEAD_MAX,
    }),
  );
  const recorded = opsOf(plan.inputs.records);
  const ops = [...recorded, skipOp(date, member, turnsBefore, recorded)];
  // ふつうは1周 (生徒の数の日数) ほどで来るので、短く数えて見つからなければ延ばす
  for (let days = 64; ; days *= 2) {
    const until = daysAfter(date, days) < last ? daysAfter(date, days) : last;
    for (const [day, { members }] of computeFrom(plan, until, ops)) {
      if (day > date && members.includes(member)) return day;
    }
    if (until === last) return null;
  }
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

/** その日に加えた変更のうち、最後のもの */
const lastChangeOn = (
  records: readonly DaydutyRecord[],
  date: string,
): DaydutyRecord | undefined =>
  records
    .filter((record) => record.ops.some((op) => op.date === date))
    .toSorted(createdOrder)
    .at(-1);

/**
 * 取り消せる変更か。後から、同じ日かそれより先の日に変更を加えていれば取り消せない。
 * 後の変更は、この変更の後の日直を見て加えたので、この変更だけを外すと、務めない日の番を使ったことになる
 */
const isUndoable = (
  record: DaydutyRecord,
  records: readonly DaydutyRecord[],
): boolean => {
  const first = record.ops.map((op) => op.date).toSorted()[0];
  return records.every(
    (other) =>
      createdOrder(other, record) <= 0 ||
      other.ops.every((op) => op.date < first),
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

export type DaydutyDayDetail = {
  date: string;
  editable: boolean;
  members: (DaydutyMember & { next_date_if_skipped?: string | null })[];
  change?: { id: string; previous_members: DaydutyMember[] };
};

/**
 * from から to までの日直に、先生が変えられる日には変えるための情報を足したもの。
 * 変えられる日の人には、その番を飛ばしたときの次の番の日を、変更を加えた日には最後の変更と
 * それを取り消したときの日直を付ける
 */
export const getDaydutyDetails = async (
  groupId: string,
  from: string,
  to: string,
): Promise<DaydutyDayDetail[]> =>
  firestore.runTransaction(
    async (tx) => {
      const plan = await loadPlan(groupId, from, to, transactionReader(tx));
      const { records } = plan.inputs;
      const computed = computeFrom(plan, to, opsOf(records));
      const names = new Map(plan.inputs.order.map((m) => [m.id, m.name]));

      return [...membersOfRange(plan, from, to, computed)].map(
        ([date, ids]): DaydutyDayDetail => {
          const day = computed.get(date);
          if (date < plan.editableFrom || day === undefined) {
            return { date, editable: false, members: named(ids, names) };
          }

          const members = named(ids, names).map((member) => ({
            ...member,
            next_date_if_skipped: nextDateIfSkipped(
              plan,
              date,
              member.id,
              day.turnsBefore,
            ),
          }));
          const change = lastChangeOn(records, date);
          if (change === undefined || !isUndoable(change, records)) {
            return { date, editable: true, members };
          }

          const without = computeFrom(
            plan,
            date,
            opsOf(records.filter((record) => record !== change)),
          );
          return {
            date,
            editable: true,
            members,
            change: {
              id: change.id,
              previous_members: named(without.get(date)?.members ?? [], names),
            },
          };
        },
      );
    },
    { readOnly: true },
  );

/** 変えられない日の日直を変えようとした */
export class DaydutyNotEditableError extends Error {}
/** その日の日直でない人を飛ばそうとした。読んだ後に日直が変わった */
export class DaydutyMemberMismatchError extends Error {}
export class DaydutyRecordNotFoundError extends Error {}
/** 後から加えた変更があり、取り消せない */
export class DaydutyRecordNotUndoableError extends Error {}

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
    const last = isoDate(
      DateTime.fromISO(todayOf(), { zone: "utc" }).plus({
        days: DAYDUTY_DAYS_AHEAD_MAX,
      }),
    );
    if (date < plan.editableFrom || date > last) {
      throw new DaydutyNotEditableError(`${date} は変えられません`);
    }
    const day = computeFrom(plan, date, opsOf(plan.inputs.records)).get(date);
    if (day === undefined || !day.members.includes(member)) {
      throw new DaydutyMemberMismatchError(
        `${member} は ${date} の日直ではありません`,
      );
    }

    const ref = groupRef(groupId).collection("dayduty_records").doc();
    tx.create(ref, {
      created_by: input.createdBy,
      created_at: FieldValue.serverTimestamp(),
      ops: [skipOp(date, member, day.turnsBefore, opsOf(plan.inputs.records))],
    });
    return ref.id;
  });

/**
 * 先生が加えた変更を取り消す。過ぎた日や確定した日の変更は取り消せない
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
    if (record.ops.some((op) => op.date < plan.editableFrom)) {
      throw new DaydutyNotEditableError(`record ${recordId} は取り消せません`);
    }
    if (!isUndoable(record, records)) {
      throw new DaydutyRecordNotUndoableError(
        `record ${recordId} の後に変更があります`,
      );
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
