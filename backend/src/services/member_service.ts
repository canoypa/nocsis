import { DateTime } from "luxon";

import { firestore } from "../clients/firebase.js";
import { AppConfig } from "../config/app_config.js";
import { isoDate } from "./dayduty_calc.js";

/**
 * 生徒は classmates に、出席番号 stuNo を付けて持つ。
 * 日直の計算が stuNo を 1 から数えるので、並べ替えや削除のたびに 1 から詰めて振り直す。
 * 先生 (role が teacher) も同じコレクションにいるが、ここでは扱わない。
 *
 * 入った日 joined_date と抜けた日 left_date (YYYY-MM-DD) を持つ。削除しても行は消さず、抜けた日を書く。
 * 入った日がない生徒は、最初からいたとして扱う。
 *
 * 外のサービスの人との結びつけは member_links に置き、名簿はどのサービスかを知らない。
 * 削除した生徒の結びつけは、外のサービスの ID が人を名指すので、名簿が消す。
 */
const CLASSMATES = "classmates";

/** 名簿の人と外のサービスの人との結びつけ。サービスごとの連携 (slack_link_service など) が読み書きする */
export const MEMBER_LINKS = "member_links";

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

/** 名簿に今いるか。抜けた生徒は、一覧にも日直にも出さない */
export const isEnrolled = (doc: FirebaseFirestore.DocumentSnapshot) =>
  doc.get("left_date") === undefined;

const today = () => isoDate(DateTime.now().setZone(AppConfig.TIMEZONE));

const toMembers = (docs: FirebaseFirestore.QueryDocumentSnapshot[]): Member[] =>
  docs
    .filter(isEnrolled)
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
    const joinedDate = today();

    return names.map((name, index) => {
      const ref = firestore.collection(CLASSMATES).doc();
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
    const ref = firestore.collection(CLASSMATES).doc(memberId);
    const doc = await tx.get(ref);
    if (
      !doc.exists ||
      doc.get("group_id") !== groupId ||
      doc.get("role") !== "student" ||
      !isEnrolled(doc)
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
