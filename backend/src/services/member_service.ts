import { firestore } from "../clients/firebase.js";

/**
 * 生徒は classmates に、出席番号 stuNo を付けて持つ。
 * 日直の計算が stuNo を 1 から数えるので、並べ替えのたびに 1 から詰めて振り直す。
 * 先生 (role が teacher) も同じコレクションにいるが、ここでは扱わない。
 */
const CLASSMATES = "classmates";

export type Member = {
  id: string;
  number: number;
  name: string;
};

export const studentsOf = (groupId: string) =>
  firestore
    .collection(CLASSMATES)
    .where("group_id", "==", groupId)
    .where("role", "==", "student");

const toMembers = (docs: FirebaseFirestore.QueryDocumentSnapshot[]): Member[] =>
  docs
    .map((doc) => ({
      id: doc.id,
      number: doc.get("stuNo") as number,
      name: doc.get("name") as string,
    }))
    .toSorted((a, b) => a.number - b.number);

/** ids の順に 1 から振り直す。番号が変わる行だけ書く */
const renumber = (
  tx: FirebaseFirestore.Transaction,
  members: Member[],
): Member[] =>
  members.map((member, index) => {
    const number = index + 1;
    if (member.number !== number) {
      tx.update(firestore.collection(CLASSMATES).doc(member.id), {
        stuNo: number,
      });
    }
    return { ...member, number };
  });

export const listMembers = async (groupId: string): Promise<Member[]> =>
  toMembers((await studentsOf(groupId).get()).docs);

/** 名前の順に、末尾の番号の続きで加える */
export const addMembers = (
  groupId: string,
  names: string[],
): Promise<Member[]> =>
  firestore.runTransaction(async (tx) => {
    const current = toMembers((await tx.get(studentsOf(groupId))).docs);
    const last = current.at(-1)?.number ?? 0;

    return names.map((name, index) => {
      const ref = firestore.collection(CLASSMATES).doc();
      const number = last + index + 1;
      tx.create(ref, {
        group_id: groupId,
        role: "student",
        stuNo: number,
        name,
      });
      return { id: ref.id, number, name };
    });
  });

export const renameMember = (
  groupId: string,
  memberId: string,
  name: string,
): Promise<Member | null> =>
  firestore.runTransaction(async (tx) => {
    const ref = firestore.collection(CLASSMATES).doc(memberId);
    const doc = await tx.get(ref);
    if (
      !doc.exists ||
      doc.get("group_id") !== groupId ||
      doc.get("role") !== "student"
    ) {
      return null;
    }

    tx.update(ref, { name });
    return { id: doc.id, number: doc.get("stuNo") as number, name };
  });

export type MemberMove = { id: string; after: string | null };

/**
 * 1人ずつ、ほかの生徒の後ろ (after が null なら先頭) へ動かし、出席番号を振り直す。
 * 番号ではなく前の人で指すので、ほかの人が足したり動かしたりしていても、送った人が見ていた並びのとおりに置ける。
 * 動かす生徒か前の生徒がいなければ、何も変えない
 */
export const moveMembers = (
  groupId: string,
  moves: MemberMove[],
): Promise<Member[] | "not_found"> =>
  firestore.runTransaction(async (tx) => {
    const order = toMembers((await tx.get(studentsOf(groupId))).docs);

    for (const { id, after } of moves) {
      const from = order.findIndex((member) => member.id === id);
      if (from === -1) return "not_found";
      const [moved] = order.splice(from, 1);
      const to =
        after === null
          ? 0
          : order.findIndex((member) => member.id === after) + 1;
      if (to === 0 && after !== null) return "not_found";
      order.splice(to, 0, moved);
    }

    return renumber(tx, order);
  });
