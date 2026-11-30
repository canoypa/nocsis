import { createHash } from "node:crypto";

import { FieldValue } from "firebase-admin/firestore";

import { collection } from "../clients/collections.js";
import { firestore } from "../clients/firebase.js";
import { isAlreadyExists } from "../clients/firestore_errors.js";
import * as schema from "../schema/firestore.js";
import { type Principal, subject } from "./principal.js";
import { type ResourceRef, type ResourceType, serialize } from "./resource.js";
import { ROLES, type RoleName } from "./roles.js";

/**
 * binding は「誰に・どのロールを・どのリソースに」の3つ組。
 *
 * doc ID を3つ組の決定的ハッシュにして、同じ付与が2行入らないようにする
 * （自動 ID だと、同じ付与が複数行入り得る）。
 * 同じ理由で、付与は何度実行しても増えない。
 */
export const bindingId = (
  subjectKey: string,
  role: RoleName,
  resourceKey: string,
): string =>
  createHash("sha256")
    .update(`${subjectKey}|${role}|${resourceKey}`)
    .digest("hex");

const assertScope = (role: RoleName, resource: ResourceRef) => {
  if (ROLES[role].scope !== resource.type) {
    throw new Error(
      `ロール ${role} は ${resource.type} に付与できません（scope: ${ROLES[role].scope}）`,
    );
  }
};

export type GrantResult = "created" | "already_granted";

/** そのリソース型に付与できるロール。scope が合わない組み合わせは型で弾く */
export type RoleForResource<T extends ResourceType> = {
  [K in RoleName]: (typeof ROLES)[K]["scope"] extends T ? K : never;
}[RoleName];

/**
 * 付与を1行作る。すでに同じ3つ組があれば作らず、created_at も書き換えない。
 *
 * 「誰が付けたか」は持たない。binding が表すのは今の状態で、付与という行為は
 * 別の事実（寿命も更新のされ方も違う）。行為の記録は Cloud Audit Logs にある。
 */
export const grant = async <R extends ResourceRef>(params: {
  principal: Principal;
  role: RoleForResource<R["type"]>;
  resource: R;
}): Promise<GrantResult> => {
  const { ref, data } = bindingDoc(params);

  try {
    await ref.create(data);

    return "created";
  } catch (err) {
    if (isAlreadyExists(err)) {
      return "already_granted";
    }

    throw err;
  }
};

/**
 * 付与の1行。ほかの書き込みと同じトランザクションで付けたいときに使う
 * （付与だけが残る・付与だけが無い、という途中の状態を作らないため）。
 */
export const bindingDoc = <R extends ResourceRef>(params: {
  principal: Principal;
  role: RoleForResource<R["type"]>;
  resource: R;
}) => {
  const { principal, role, resource } = params;

  // 型でも弾いているが、CLI のように実行時に組み立てる経路があるので確かめる
  assertScope(role, resource);

  const subjectKey = subject(principal);
  const resourceKey = serialize(resource);

  // 区切りを含む ID を通すと、別の3つ組が同じ doc ID になり得る
  if (subjectKey.includes("|") || resourceKey.includes("|")) {
    throw new Error("subject と resource に | は使えません");
  }

  return {
    ref: collection(schema.role_bindings).doc(
      bindingId(subjectKey, role, resourceKey),
    ),
    data: {
      subject: subjectKey,
      role,
      resource: resourceKey,
      created_at: FieldValue.serverTimestamp(),
    },
  };
};

export type RevokeResult = "deleted" | "not_granted";

/**
 * 付与を外す。認可と同じくフィールドで探す（doc ID で消すと、手で入れた行のように
 * ID がハッシュでない行が残り、権限も残る）。
 */
export const revoke = async (params: {
  principal: Principal;
  role: RoleName;
  resource: ResourceRef;
}): Promise<RevokeResult> => {
  const { principal, role, resource } = params;

  assertScope(role, resource);

  const snapshot = await collection(schema.role_bindings)
    .where("subject", "==", subject(principal))
    .where("role", "==", role)
    .where("resource", "==", serialize(resource))
    .get();

  if (snapshot.empty) {
    return "not_granted";
  }

  const batch = firestore.batch();
  for (const doc of snapshot.docs) {
    batch.delete(doc.ref);
  }
  await batch.commit();

  return "deleted";
};
