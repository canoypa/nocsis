import { firestore } from "../clients/firebase.js";

/**
 * 生徒は classmates に、出席番号 stuNo を付けて持つ。
 * 日直の計算が stuNo を 1 から数えるので、並べ替えのたびに 1 から詰めて振り直す。
 * 先生 (role が teacher) も同じコレクションにいるが、ここでは扱わない。
 */
const CLASSMATES = "classmates";

/**
 * グループの生徒の上限。並べ替えは全員の ID を1つの要求で受け取るので、要求の大きさを抑えるため人数に上限を置く。
 * 1クラスの人数を十分に超える数
 */
export const MEMBER_LIMIT = 500;

/** 加えると生徒が上限を超える */
export class MemberLimitError extends Error {}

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
    if (current.length + names.length > MEMBER_LIMIT)
      throw new MemberLimitError(`生徒は${MEMBER_LIMIT}人まで`);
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

/**
 * ids の順に並べ替える。ids はグループの生徒全員でないといけない。
 * 画面を開いた後にほかの人が足したり消したりしていたら、並べ替えずに "mismatch" を返す
 */
export const reorderMembers = (
  groupId: string,
  ids: string[],
): Promise<Member[] | "mismatch"> =>
  firestore.runTransaction(async (tx) => {
    const current = toMembers((await tx.get(studentsOf(groupId))).docs);
    const byId = new Map(current.map((member) => [member.id, member]));

    const ordered = ids.flatMap((id) => byId.get(id) ?? []);

    if (ordered.length !== ids.length || ids.length !== current.length) {
      return "mismatch";
    }

    return renumber(tx, ordered);
  });
