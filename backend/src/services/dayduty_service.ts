import type {
  DocumentData,
  DocumentReference,
  DocumentSnapshot,
  Query,
  QuerySnapshot,
  Transaction,
} from "firebase-admin/firestore";
import { DateTime } from "luxon";

import { firestore } from "../clients/firebase.js";
import { AppConfig } from "../config/app_config.js";
import { collection } from "../firestore/collection.js";
import { classmates } from "../firestore/schema.js";
import {
  computeDayduty,
  type DaydutyOp,
  type DaydutyRule,
  isoDate,
} from "./dayduty_calc.js";
import { isEnrolled } from "./member_service.js";

export type DaydutyMember = { id: string; name: string };

/** 開始日や生徒がないなど、日直を決められないグループ */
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

/**
 * 日直を数え始める日 (YYYY-MM-DD)。開始日は時刻を持つことがあるので、日本時間のその日にする
 */
export const startDateOf = (group: DocumentData | undefined): string => {
  if (!group?.dayduty_start_date) {
    throw new DaydutyNotConfiguredError("dayduty_start_date is not set");
  }
  const start = DateTime.fromISO(group.dayduty_start_date, {
    zone: AppConfig.TIMEZONE,
  });
  if (!start.isValid) {
    throw new DaydutyNotConfiguredError(
      "日直開始日のフォーマットが正しくありません",
    );
  }
  return isoDate(start);
};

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
  const [groupSnapshot, order, first, last, records, rules, finalized] =
    await Promise.all([
      read.doc(group),
      loadOrder(groupId, read),
      read.query(group.collection("dayduty_days").orderBy("date").limit(1)),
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
    group: groupSnapshot.data(),
    order,
    firstFinalized: first.docs[0]?.get("date") as string | undefined,
    lastFinalized: last.docs[0]?.get("date") as string | undefined,
    ops: records.docs.flatMap((doc) => (doc.get("ops") ?? []) as DaydutyOp[]),
    rules: rules.docs.map((doc) => doc.data() as DaydutyRule),
    finalized: finalized.docs.map((doc) => ({
      date: doc.get("date") as string,
      members: doc.get("members") as string[],
    })),
  };
};

const loadTurns = async (groupId: string, read: Reader): Promise<Turns> => {
  const snapshot = await read.query(
    groupRef(groupId).collection("dayduty_members"),
  );
  return Object.fromEntries(
    snapshot.docs.map((doc) => [doc.id, doc.get("turns") as number]),
  );
};

/**
 * from から to まで (YYYY-MM-DD、どちらも含む) の日直
 *
 * 開始日から今の名簿で数える。帳簿に書いた日は書いてあるとおりに返し、その先は最後の帳簿から
 * 続きを数える。帳簿は数え直さないためと、名簿が変わっても過ぎた日を変えないためにあり、なくても
 * 名簿が変わっていなければ同じ結果になる。何も書かない
 */
export const getDayduty = async (
  groupId: string,
  from: string,
  to: string,
): Promise<DaydutyOfDay[]> =>
  // 確定ジョブが最後の確定日と使った番の数を一緒に書き換えるので、同じ時点のものを読む
  firestore.runTransaction(
    (tx) => readDayduty(groupId, from, to, transactionReader(tx)),
    { readOnly: true },
  );

const readDayduty = async (
  groupId: string,
  from: string,
  to: string,
  read: Reader,
): Promise<DaydutyOfDay[]> => {
  const { group, order, firstFinalized, lastFinalized, ops, rules, finalized } =
    await loadInputs(groupId, from, to, read);
  const orderIds = order.map((m) => m.id);

  const members = new Map<string, string[]>();
  const compute = (start: { from: string; turns: Turns }, until: string) => {
    const { days } = computeDayduty({
      order: orderIds,
      turns: start.turns,
      from: start.from,
      to: until,
      ops,
      rules,
    });
    for (const day of days) {
      if (!members.has(day.date)) members.set(day.date, day.members);
    }
  };

  for (const day of finalized) {
    members.set(day.date, day.members);
  }

  // 最初の帳簿より前は、開始日から全員 0 回で数える。帳簿がなくても同じ結果になる
  const beforeLedger =
    firstFinalized === undefined || to < firstFinalized
      ? to
      : daysAfter(firstFinalized, -1);
  if (from <= beforeLedger) {
    compute({ from: startDateOf(group), turns: {} }, beforeLedger);
  }
  if (lastFinalized !== undefined && lastFinalized < to) {
    compute(
      {
        from: daysAfter(lastFinalized, 1),
        turns: await loadTurns(groupId, read),
      },
      to,
    );
  }

  const names = new Map(order.map((m) => [m.id, m.name]));
  const result: DaydutyOfDay[] = [];
  for (let date = from; date <= to; date = daysAfter(date, 1)) {
    result.push({
      date,
      members: (members.get(date) ?? []).flatMap((id) => {
        const name = names.get(id);
        return name === undefined ? [] : [{ id, name }];
      }),
    });
  }
  return result;
};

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
