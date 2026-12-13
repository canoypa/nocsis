import { firestore } from "../clients/firebase.js";
import { collection } from "../firestore/collection.js";
import { dayduty_rules } from "../firestore/schema.js";
import {
  type DaydutyMember,
  loadOrder,
  transactionReader,
} from "./dayduty_service.js";

export class DaydutyRuleNotFoundError extends Error {}
/** 指した生徒がグループにいない */
export class DaydutyRuleMemberNotFoundError extends Error {}

/** member が無ければクラス全体の決まり (日直のない日) */
export type DaydutyRuleInput = {
  member?: string;
  summary?: string;
  start?: { date: string };
  end?: { date: string };
  recurrence?: string;
};

export type DaydutyRuleView = Omit<DaydutyRuleInput, "member"> & {
  id: string;
  member?: DaydutyMember;
};

const rulesOf = (groupId: string) => collection(dayduty_rules, { groupId });

// 項目が無いことで「付けない」を表すので、undefined の項目を書かない
const fieldsOf = ({
  member,
  summary,
  start,
  end,
  recurrence,
}: DaydutyRuleInput) => ({
  ...(member === undefined ? {} : { member }),
  ...(summary === undefined ? {} : { summary }),
  ...(start === undefined ? {} : { start }),
  ...(end === undefined ? {} : { end }),
  ...(recurrence === undefined ? {} : { recurrence }),
});

/**
 * 日直のない日を先に、続けて今いる生徒の除外日を出席番号の順に返す。
 * 抜けた生徒の除外日は、日直の計算でも使わないので出さない
 */
export const listDaydutyRules = async (
  groupId: string,
): Promise<DaydutyRuleView[]> => {
  const [order, rules] = await firestore.runTransaction(
    (tx) =>
      Promise.all([
        loadOrder(groupId, transactionReader(tx)),
        tx.get(rulesOf(groupId)),
      ]),
    { readOnly: true },
  );
  const position = new Map(order.map((member, index) => [member.id, index]));
  const rank = ({ member }: DaydutyRuleView) =>
    member === undefined ? -1 : (position.get(member.id) ?? 0);

  return rules.docs
    .flatMap((doc): DaydutyRuleView[] => {
      const { member, ...fields } = fieldsOf(doc.data());
      if (member === undefined) return [{ ...fields, id: doc.id }];
      const index = position.get(member);
      return index === undefined
        ? []
        : [{ ...fields, id: doc.id, member: order[index] }];
    })
    .toSorted(
      (a, b) =>
        rank(a) - rank(b) ||
        (a.start?.date ?? "").localeCompare(b.start?.date ?? "") ||
        a.id.localeCompare(b.id),
    );
};

/** 指した生徒が今いるか確かめて返す。指していなければ undefined */
const enrolledStudent = async (
  groupId: string,
  member: string | undefined,
  tx: FirebaseFirestore.Transaction,
): Promise<DaydutyMember | undefined> => {
  if (member === undefined) return undefined;
  const order = await loadOrder(groupId, transactionReader(tx));
  const student = order.find((student) => student.id === member);
  if (student === undefined) {
    throw new DaydutyRuleMemberNotFoundError(
      `member ${member} is not a student of group ${groupId}`,
    );
  }
  return student;
};

export const createDaydutyRule = (
  groupId: string,
  rule: DaydutyRuleInput,
): Promise<DaydutyRuleView> =>
  firestore.runTransaction(async (tx) => {
    const member = await enrolledStudent(groupId, rule.member, tx);
    const ref = rulesOf(groupId).doc();
    const stored = fieldsOf(rule);
    const { member: _, ...fields } = stored;
    tx.create(ref, stored);
    return { ...fields, id: ref.id, ...(member && { member }) };
  });

/** 中身をまるごと置き換える */
export const replaceDaydutyRule = (
  groupId: string,
  ruleId: string,
  rule: DaydutyRuleInput,
): Promise<DaydutyRuleView> =>
  firestore.runTransaction(async (tx) => {
    const ref = rulesOf(groupId).doc(ruleId);
    if (!(await tx.get(ref)).exists) {
      throw new DaydutyRuleNotFoundError(`rule ${ruleId} does not exist`);
    }
    const member = await enrolledStudent(groupId, rule.member, tx);
    const stored = fieldsOf(rule);
    const { member: _, ...fields } = stored;
    tx.set(ref, stored);
    return { ...fields, id: ruleId, ...(member && { member }) };
  });

export const deleteDaydutyRule = (
  groupId: string,
  ruleId: string,
): Promise<void> =>
  firestore.runTransaction(async (tx) => {
    const ref = rulesOf(groupId).doc(ruleId);
    if (!(await tx.get(ref)).exists) {
      throw new DaydutyRuleNotFoundError(`rule ${ruleId} does not exist`);
    }
    tx.delete(ref);
  });
