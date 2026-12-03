import { HTTPException } from "hono/http-exception";

import { firestore } from "../../clients/firebase.js";

/**
 * グループが無ければ 404 にする。認可はグループを読まずに決まるので、
 * binding が残ったままグループが消えていると通ってしまう (group_existence.spec.ts)
 */
export const assertGroupExists = async (groupId: string) => {
  const snapshot = await firestore.collection("groups").doc(groupId).get();
  if (!snapshot.exists) {
    throw new HTTPException(404, { message: "グループが存在しません。" });
  }
};
