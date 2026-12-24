import type {
  Firestore,
  QueryDocumentSnapshot,
} from "firebase-admin/firestore";

const WEEKEND = { recurrence: "RRULE:FREQ=WEEKLY;BYDAY=SA,SU", enabled: false };

/** 土曜日か日曜日に毎週当たる、クラス全体の決まりか */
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

export type WeekendRuleTarget = { id: string; name: unknown; missing: boolean };

/**
 * 土日の日直のない日を、無効な状態で各グループに入れる。
 * すでに土日の決まりがあるグループには入れない。apply が false なら、入れるグループを調べるだけで書かない
 */
export const addWeekendRules = async (
  firestore: Firestore,
  { apply }: { apply: boolean },
): Promise<WeekendRuleTarget[]> => {
  const targets: WeekendRuleTarget[] = [];
  const groups = await firestore.collection("groups").select("name").get();

  for (const group of groups.docs) {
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
    targets.push({ id, name: group.get("name"), missing });
  }
  return targets;
};
