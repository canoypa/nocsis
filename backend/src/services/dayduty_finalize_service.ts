import type { DocumentData, Transaction } from "firebase-admin/firestore";
import { FieldValue } from "firebase-admin/firestore";
import { DateTime } from "luxon";

import { firestore } from "../clients/firebase.js";
import { AppConfig } from "../config/app_config.js";
import {
  computeDayduty,
  type DaydutyOp,
  type DaydutyRule,
  isoDate,
} from "./dayduty_calc.js";

type Turns = Record<string, number>;

/** 開始日や生徒がないなど、日直を決められないグループ */
export class DaydutyNotConfiguredError extends Error {}

const groupRef = (groupId: string) =>
  firestore.collection("groups").doc(groupId);

const daysAfter = (date: string, days: number) =>
  isoDate(DateTime.fromISO(date, { zone: "utc" }).plus({ days }));

/**
 * 日直を数え始める日 (YYYY-MM-DD)。開始日は時刻を持つことがあるので、日本時間のその日にする
 */
const startDateOf = (group: DocumentData | undefined): string => {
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

const readInputs = async (tx: Transaction, groupId: string) => {
  const group = groupRef(groupId);
  const [groupSnapshot, classmates, last, members, records, rules] =
    await Promise.all([
      tx.get(group),
      // role でも絞ると (group_id, role, stuNo) の複合インデックスが要る。
      // (group_id, stuNo) はあるので、それで読んで先生は後で外す
      tx.get(
        firestore
          .collection("classmates")
          .where("group_id", "==", groupId)
          .orderBy("stuNo"),
      ),
      tx.get(group.collection("dayduty_days").orderBy("date", "desc").limit(1)),
      tx.get(group.collection("dayduty_members")),
      tx.get(group.collection("dayduty_records")),
      tx.get(group.collection("dayduty_rules")),
    ]);

  return {
    group: groupSnapshot.data(),
    students: classmates.docs
      .filter((doc) => doc.get("role") === "student")
      .map((doc) => doc.id),
    lastFinalized: last.docs[0]?.get("date") as string | undefined,
    turns: Object.fromEntries<number>(
      members.docs.map((doc) => [doc.id, doc.get("turns") as number]),
    ),
    ops: records.docs.flatMap((doc) => (doc.get("ops") ?? []) as DaydutyOp[]),
    rules: rules.docs.map((doc) => doc.data() as DaydutyRule),
  };
};

/**
 * 最後に確定した日の翌日から until (YYYY-MM-DD) までを確定する。確定した日の数を返す
 *
 * まだ確定した日がなければ、開始日から全員 0 回で数え、until の日と全員の使った番の数だけを書く。
 * 帳簿は数え直さずに続きから始めるためのもので、なくても開始日から数えれば同じ結果になる
 */
export const finalizeDayduty = async (
  groupId: string,
  until: string,
): Promise<number> => {
  // 再試行や手での再実行では、書く日がないグループが多い。そのときは最後の日を1件読むだけで終え、名簿などを読まない
  const last = await groupRef(groupId)
    .collection("dayduty_days")
    .orderBy("date", "desc")
    .limit(1)
    .get();
  const lastDate = last.docs[0]?.get("date") as string | undefined;
  if (lastDate !== undefined && lastDate >= until) return 0;

  return firestore.runTransaction(async (tx) => {
    const { group, students, lastFinalized, turns, ops, rules } =
      await readInputs(tx, groupId);
    if (lastFinalized !== undefined && lastFinalized >= until) return 0;

    const ref = groupRef(groupId);
    const writeDay = (date: string, members: string[], changed: Turns) => {
      tx.create(ref.collection("dayduty_days").doc(date), {
        date,
        members,
        turns: changed,
        finalized_at: FieldValue.serverTimestamp(),
      });
    };
    const writeTurns = (changed: Turns) => {
      for (const [id, value] of Object.entries(changed)) {
        tx.set(ref.collection("dayduty_members").doc(id), { turns: value });
      }
    };

    if (lastFinalized === undefined) {
      const from = startDateOf(group);
      if (until < from) return 0;
      if (students.length === 0) {
        throw new DaydutyNotConfiguredError("No students found in group");
      }
      const counted = computeDayduty({
        order: students,
        turns: {},
        from,
        to: until,
        ops,
        rules,
      });
      const last = counted.days[counted.days.length - 1];
      writeDay(last.date, last.members, counted.turns);
      writeTurns(counted.turns);
      return 1;
    }

    const { days } = computeDayduty({
      order: students,
      turns,
      from: daysAfter(lastFinalized, 1),
      to: until,
      ops,
      rules,
    });
    const changed: Turns = {};
    for (const day of days) {
      writeDay(day.date, day.members, day.turns);
      Object.assign(changed, day.turns);
    }
    writeTurns(changed);
    return days.length;
  });
};

/**
 * すべてのグループで、昨日までの日直を確定する。確定できなかったグループの ID を返す
 */
export const finalizeAllDayduty = async (now: DateTime): Promise<string[]> => {
  const yesterday = isoDate(now.setZone(AppConfig.TIMEZONE).minus({ days: 1 }));
  const groups = await firestore.collection("groups").select().get();

  const failed: string[] = [];
  for (const group of groups.docs) {
    try {
      await finalizeDayduty(group.id, yesterday);
    } catch (err) {
      if (err instanceof DaydutyNotConfiguredError) {
        console.warn("日直を確定できないグループを飛ばしました", {
          group: group.id,
          reason: err.message,
        });
        continue;
      }
      console.error("日直の確定に失敗しました", { group: group.id, err });
      failed.push(group.id);
    }
  }
  return failed;
};
