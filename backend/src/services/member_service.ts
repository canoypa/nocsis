import { firestore } from "../clients/firebase.js";

/**
 * 生徒は classmates に、出席番号 stuNo を付けて持つ。
 * 日直の計算が stuNo を 1 から数えるので、番号は 1 から隙間なく振る。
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
