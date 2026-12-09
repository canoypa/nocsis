import { DateTime } from "luxon";

import { firestore } from "../clients/firebase.js";
import { AppConfig } from "../config/app_config.js";
import { collection, type Doc } from "../firestore/collection.js";
import { classmates } from "../firestore/schema.js";
import { isoDate } from "./dayduty_calc.js";

/**
 * 生徒は classmates に、出席番号 stuNo を付けて持つ。
 * 日直の計算が stuNo を 1 から数えるので、並べ替えや削除のたびに 1 から詰めて振り直す。
 * 先生 (role が teacher) も同じコレクションにいるが、ここでは扱わない。
 *
 * 入った日 joined_date と抜けた日 left_date (YYYY-MM-DD) を持つ。削除しても行は消さず、抜けた日を書く。
 * 入った日がない生徒は、最初からいたとして扱う。
 *
 * 外のサービスの人との結びつけは member_links に置き、メンバーはどのサービスかを知らない。
 * 削除した生徒の結びつけは、外のサービスの ID が人を名指すので、メンバーを消すときに消す。
 */
/** メンバーと外のサービスの人との結びつけ。サービスごとの連携 (slack_link_service など) が読み書きする */
export const MEMBER_LINKS = "member_links";

export type Member = {
  id: string;
  number: number;
  name: string;
};

export const studentsOf = (groupId: string) =>
  collection(classmates)
    .where("group_id", "==", groupId)
    .where("role", "==", "student");

/** 今いる生徒か。抜けた生徒は、一覧にも日直にも出さない */
export const isEnrolled = <T extends FirebaseFirestore.DocumentData>(
  doc: FirebaseFirestore.DocumentSnapshot<T>,
) => doc.get("left_date") === undefined;

const today = () => isoDate(DateTime.now().setZone(AppConfig.TIMEZONE));

const toMembers = (
  docs: FirebaseFirestore.QueryDocumentSnapshot<Doc<typeof classmates>>[],
): Member[] =>
  docs
    .filter(isEnrolled)
    .flatMap((doc) => {
      const data = doc.data();
      return "stuNo" in data
        ? [{ id: doc.id, number: data.stuNo, name: data.name }]
        : [];
    })
    .toSorted((a, b) => a.number - b.number);

/** ids の順に 1 から振り直す。番号が変わる行だけ書く */
const renumber = (
  tx: FirebaseFirestore.Transaction,
  members: Member[],
): Member[] =>
  members.map((member, index) => {
    const number = index + 1;
    if (member.number !== number) {
      tx.update(collection(classmates).doc(member.id), {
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
    const joinedDate = today();

    return names.map((name, index) => {
      const ref = collection(classmates).doc();
      const number = last + index + 1;
      tx.create(ref, {
        group_id: groupId,
        role: "student",
        stuNo: number,
        name,
        joined_date: joinedDate,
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
    const ref = collection(classmates).doc(memberId);
    const doc = await tx.get(ref);
    const data = doc.data();
    if (data?.group_id !== groupId || !("stuNo" in data) || !isEnrolled(doc)) {
      return null;
    }

    tx.update(ref, { name });
    return { id: memberId, number: data.stuNo, name };
  });

/** after と before は、どちらか1つだけが入っている (API の検証で確かめてある) */
export type MemberMove = {
  id: string;
  after?: string | null;
  before?: string;
};

/**
 * 1人ずつ、ほかの生徒の前か後ろ (after が null なら先頭) へ動かし、出席番号を振り直す。
 * 番号ではなく前後の人で指すので、ほかの人が足したり動かしたりしていても、送った人が見ていた並びのとおりに置ける。
 * 動かす生徒か、指した前後の生徒がいなければ、何も変えない
 */
export const moveMembers = (
  groupId: string,
  moves: MemberMove[],
): Promise<Member[] | "not_found"> =>
  firestore.runTransaction(async (tx) => {
    const order = toMembers((await tx.get(studentsOf(groupId))).docs);

    for (const move of moves) {
      const from = order.findIndex((member) => member.id === move.id);
      if (from === -1) return "not_found";
      const [moved] = order.splice(from, 1);
      const to = destinationOf(order, move);
      if (to === undefined) return "not_found";
      order.splice(to, 0, moved);
    }

    return renumber(tx, order);
  });

/** 指した生徒がいなければ undefined */
const destinationOf = (
  order: Member[],
  move: MemberMove,
): number | undefined => {
  const { after, before } = move;
  if (before !== undefined) {
    const index = order.findIndex((member) => member.id === before);
    return index === -1 ? undefined : index;
  }
  if (after === null) return 0;
  const index = order.findIndex((member) => member.id === after);
  return index === -1 ? undefined : index + 1;
};

/**
 * 抜けた日を書き、残りを詰めて振り直す。
 * グループにいない ID があれば、何もせずに "not_found" を返す
 */
export const removeMembers = (
  groupId: string,
  ids: string[],
): Promise<Member[] | "not_found"> =>
  firestore.runTransaction(async (tx) => {
    const students = (await tx.get(studentsOf(groupId))).docs;
    const current = toMembers(students);
    const removing = new Set(ids);
    const links = await tx.get(
      firestore.collection(MEMBER_LINKS).where("group_id", "==", groupId),
    );

    if (!ids.every((id) => current.some((member) => member.id === id))) {
      return "not_found";
    }

    const leftDate = today();
    for (const doc of students.filter((doc) => removing.has(doc.id))) {
      // 日直の帳簿や記録が ID で指すので、行は残す。
      // 残すのは ID・グループ・在籍期間だけにし、名前や連絡先など人を名指す値は、項目を挙げずにまとめて消す。
      // 出席番号も消す。残すと、今いる生徒と番号が重なる。left_date を知らない版も、stuNo の無い行は並べない
      const joinedDate = doc.get("joined_date") as string | undefined;
      tx.set(doc.ref, {
        group_id: groupId,
        role: "student",
        ...(joinedDate === undefined ? {} : { joined_date: joinedDate }),
        left_date: leftDate,
      });
    }
    for (const link of links.docs) {
      if (removing.has(link.get("member_id") as string)) tx.delete(link.ref);
    }
    return renumber(
      tx,
      current.filter((member) => !removing.has(member.id)),
    );
  });
