import type { QueryDocumentSnapshot } from "firebase-admin/firestore";

import type { RunnerTask } from "../lib/runner_task.js";

const WEEKEND = { recurrence: "RRULE:FREQ=WEEKLY;BYDAY=SA,SU", enabled: false };

/** 土曜日か日曜日を選んだ週ごとの繰り返し (隔週などを含む) で、クラス全体の決まりか */
const isWeekendRule = (rule: QueryDocumentSnapshot): boolean => {
  const recurrence = rule.get("recurrence") as unknown;
  if (rule.get("member") !== undefined || typeof recurrence !== "string") {
    return false;
  }
  const parts = new Map(
    recurrence
      .replace(/^RRULE:/, "")
      .split(";")
      .map((part) => part.split("=", 2) as [string, string]),
  );
  const days = parts.get("BYDAY")?.split(",") ?? [];
  return (
    parts.get("FREQ") === "WEEKLY" &&
    (days.includes("SA") || days.includes("SU"))
  );
};

/**
 * 土日の日直のない日を、無効な状態で各グループに入れる。
 * すでに土日の決まりがあるグループには、同じものが2つ並ばないよう入れない
 */
export const run: RunnerTask = async ({ firestore, apply }) => {
  const counts = { scanned: 0, matched: 0, written: 0 };
  const groups = await firestore.collection("groups").select("name").get();

  for (const group of groups.docs) {
    counts.scanned++;
    const { id, ref } = group;
    const rules = ref.collection("dayduty_rules");
    // 読んでから書くまでの間に先生が土日の決まりを加えても、二重にしない
    const missing = await firestore.runTransaction(async (tx) => {
      const [current, { docs }] = await Promise.all([
        tx.get(ref),
        tx.get(rules),
      ]);
      if (!current.exists || docs.some(isWeekendRule)) return false;
      if (apply) tx.create(rules.doc(), WEEKEND);
      return true;
    });
    console.info(
      `${group.get("name")} (${id}): ${missing ? "入れる" : "すでに土日の決まりがあるので入れない"}`,
    );
    if (!missing) continue;
    counts.matched++;
    if (apply) counts.written++;
  }
  return counts;
};
