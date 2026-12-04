import { firestore } from "../clients/firebase.js";
import { collection, type Doc } from "../firestore/collection.js";
import { classmates } from "../firestore/schema.js";
import { MEMBER_LINKS } from "./member_service.js";

/**
 * 先生は classmates に、role を teacher にして持つ。日直の通知を受け取る。
 * 生徒と違って出席番号を持たず、日直の順番にも入らない。
 *
 * 削除すると行ごと消す。生徒と違い、日直の帳簿や記録が先生の ID を指し続けることはない。
 * 外のサービスとの結びつけ (member_links) も、人を名指すので一緒に消す。
 */
export type Teacher = {
  id: string;
  name: string;
};

const teachersOf = (groupId: string) =>
  collection(classmates)
    .where("group_id", "==", groupId)
    .where("role", "==", "teacher");

const byName = new Intl.Collator("ja");

const toTeacher = (
  doc: FirebaseFirestore.DocumentSnapshot<Doc<typeof classmates>>,
): Teacher => {
  const data = doc.data();
  if (data?.role !== "teacher" || data.name === undefined) {
    // 名前の無い古い行は、画面から扱えるようにする前にスクリプトで名前を入れる
    throw new Error(`classmates/${doc.id} の先生に名前がありません`);
  }
  return { id: doc.id, name: data.name };
};

const toTeachers = (
  docs: FirebaseFirestore.QueryDocumentSnapshot<Doc<typeof classmates>>[],
): Teacher[] =>
  docs.map(toTeacher).toSorted((a, b) => byName.compare(a.name, b.name));

export const listTeachers = async (groupId: string): Promise<Teacher[]> =>
  toTeachers((await teachersOf(groupId).get()).docs);

export const addTeacher = async (
  groupId: string,
  name: string,
): Promise<Teacher> => {
  const ref = collection(classmates).doc();
  await ref.create({ group_id: groupId, role: "teacher", name });
  return { id: ref.id, name };
};

export const renameTeacher = (
  groupId: string,
  teacherId: string,
  name: string,
): Promise<Teacher | null> =>
  firestore.runTransaction(async (tx) => {
    const ref = collection(classmates).doc(teacherId);
    const data = (await tx.get(ref)).data();
    if (data?.group_id !== groupId || data.role !== "teacher") return null;

    tx.update(ref, { name });
    return { id: teacherId, name };
  });

/**
 * 先生を消し、残りを返す。
 * グループにいない ID があれば、何もせずに "not_found" を返す
 */
export const removeTeachers = (
  groupId: string,
  ids: string[],
): Promise<Teacher[] | "not_found"> =>
  firestore.runTransaction(async (tx) => {
    const teachers = (await tx.get(teachersOf(groupId))).docs;
    const links = await tx.get(
      firestore.collection(MEMBER_LINKS).where("group_id", "==", groupId),
    );
    const removing = new Set(ids);

    if (!ids.every((id) => teachers.some((doc) => doc.id === id))) {
      return "not_found";
    }

    for (const doc of teachers) {
      if (removing.has(doc.id)) tx.delete(doc.ref);
    }
    for (const link of links.docs) {
      if (removing.has(link.get("member_id") as string)) tx.delete(link.ref);
    }
    return toTeachers(teachers.filter((doc) => !removing.has(doc.id)));
  });
