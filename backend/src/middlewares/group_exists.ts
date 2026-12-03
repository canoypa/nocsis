import assert from "node:assert";

import { createMiddleware } from "hono/factory";
import { HTTPException } from "hono/http-exception";

import { firestore } from "../clients/firebase.js";

/**
 * パスパラメータのグループが無ければ 404 にする。認可の後に置く。
 * 認可は binding だけを見てグループを読まないので、binding が残ったままグループが消えていると通ってしまう
 * (deleted_group.spec.ts)。処理の中でグループを読まないルートに付ける
 */
export const groupExists = (paramName: string) =>
  createMiddleware(async (c, next) => {
    const groupId = c.req.param(paramName);
    assert(groupId, `パスパラメータ ${paramName} がありません`);

    const snapshot = await firestore.collection("groups").doc(groupId).get();
    if (!snapshot.exists) {
      throw new HTTPException(404, { message: "グループが存在しません。" });
    }
    await next();
  });
