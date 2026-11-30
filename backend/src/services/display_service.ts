import assert from "node:assert";
import { randomInt } from "node:crypto";

import {
  type DocumentReference,
  type DocumentSnapshot,
  FieldValue,
  Timestamp,
} from "firebase-admin/firestore";

import { bindingDoc, revoke } from "../authz/binding.js";
import { subject, user } from "../authz/principal.js";
import { group } from "../authz/resource.js";
import { collection } from "../clients/collections.js";
import { auth, firestore } from "../clients/firebase.js";
import { isAlreadyExists } from "../clients/firestore_errors.js";
import * as schema from "../schema/firestore.js";

const CODE_TTL_MS = 10 * 60 * 1000;
/** 10分に10回まで。100万通りを当てるには、1日で0.15%ほどしか試せない */
const FAILURE_LIMIT = 10;
const FAILURE_WINDOW_MS = 10 * 60 * 1000;

const displays = (groupId: string) => collection(schema.displays, { groupId });
const pairings = () => collection(schema.display_pairings);

export type Display = {
  id: string;
  name: string;
  created_at: string;
  removed_at: string | null;
};

const toDisplay = (
  doc: DocumentSnapshot<schema.Doc<typeof schema.displays>>,
): Display => {
  const data = doc.data();
  // 書いた直後か、あると確かめたドキュメントだけを渡す
  assert(data, `ディスプレイ ${doc.id} がありません`);
  return {
    id: doc.id,
    name: data.name,
    created_at: data.created_at.toDate().toISOString(),
    removed_at: data.removed_at?.toDate().toISOString() ?? null,
  };
};

/**
 * 端末用のコードを発行する。1台につき使えるコードは1つだけにし、前のコードは消す。
 *
 * コードの総当たりで得られるのは「待っている端末を自分のグループに入れること」だけ
 * （登録には role_binding.create が要る）。それも外した回数で止める。
 */
export const issuePairing = async (
  uid: string,
): Promise<{ code: string; expires_at: string }> => {
  const expiresAt = Timestamp.fromMillis(Date.now() + CODE_TTL_MS);

  // 6桁は100万通りなので、使用中のコードとはまず重ならない。重なったら引き直す
  for (let attempt = 0; attempt < 5; attempt++) {
    const code = randomInt(0, 1_000_000).toString().padStart(6, "0");
    const ref = pairings().doc(code);

    try {
      await firestore.runTransaction(async (tx) => {
        // 前のコードを消すのも同じトランザクションで。外でやると、同時に呼ばれたときに2つ残る
        const previous = await tx.get(pairings().where("uid", "==", uid));
        const existing = await tx.get(ref);

        const data = existing.data();
        if (data !== undefined && isLive(data)) {
          throw new CodeInUse();
        }

        for (const doc of previous.docs) tx.delete(doc.ref);
        tx.set(ref, { uid, expires_at: expiresAt });
      });

      return { code, expires_at: expiresAt.toDate().toISOString() };
    } catch (err) {
      if (err instanceof CodeInUse || isAlreadyExists(err)) continue;
      throw err;
    }
  }

  throw new Error("コードを発行できませんでした");
};

/**
 * 端末が登録をやめる。コードを消し、匿名アカウントも消す。
 *
 * 付与の有無とコードの削除を同じトランザクションで見るので、登録と同時に呼ばれても、
 * 登録された端末のアカウントを消すことはない。
 */
export const cancelPairing = async (
  uid: string,
): Promise<"cancelled" | "registered"> => {
  const registered = await firestore.runTransaction(async (tx) => {
    const bindings = await tx.get(
      collection(schema.role_bindings).where(
        "subject",
        "==",
        subject(user(uid)),
      ),
    );
    // グループが消えても付与が残っていることがある。それは登録とみなさない
    const groups = bindings.docs.flatMap((doc) => {
      // 定義は読むときに検査しないので、手で入れた行に resource がないこともある
      const { resource } = doc.data() as { resource?: unknown };
      return typeof resource === "string"
        ? [collection(schema.groups).doc(resource.replace(/^group:/, ""))]
        : [];
    });
    const existing = groups.length > 0 ? await tx.getAll(...groups) : [];
    if (existing.some((snapshot) => snapshot.exists)) return true;

    const issued = await tx.get(pairings().where("uid", "==", uid));
    for (const doc of issued.docs) tx.delete(doc.ref);
    for (const doc of bindings.docs) tx.delete(doc.ref);

    return false;
  });

  if (registered) return "registered";

  if (await isAnonymous(uid)) {
    await auth.deleteUser(uid).catch((err) => {
      if (!isUserNotFound(err)) throw err;
    });
  }

  return "cancelled";
};

const isLive = (data: { expires_at: Timestamp }) =>
  data.expires_at.toMillis() > Date.now();

class CodeInUse extends Error {}

export type RegisterResult =
  | { ok: true; display: Display }
  | { ok: false; reason: "code_not_found" | "too_many_attempts" };

/**
 * コードを使い切り、端末をグループの教室ディスプレイにする。
 * コードの消費・記録・付与を1つのトランザクションにし、どれかだけが残る状態を作らない。
 */
export const registerDisplay = async (params: {
  callerUid: string;
  groupId: string;
  code: string;
  name?: string;
}): Promise<RegisterResult> => {
  const { callerUid, groupId, code, name } = params;
  const failureRef = collection(schema.display_pairing_failures).doc(callerUid);

  if (await tooManyFailures(failureRef)) {
    return { ok: false, reason: "too_many_attempts" };
  }

  const pairingRef = pairings().doc(code);

  const uid = await firestore.runTransaction(async (tx) => {
    const pairing = (await tx.get(pairingRef)).data();
    if (pairing === undefined || !isLive(pairing)) return undefined;

    const { uid } = pairing;
    const binding = bindingDoc({
      principal: user(uid),
      role: "roles/group.display",
      resource: group(groupId),
    });
    const existingBinding = await tx.get(binding.ref);
    // 同時に登録された端末と同じ番号にならないよう、名前もトランザクションの中で読む
    const others = name
      ? undefined
      : (await tx.get(displays(groupId))).docs.filter((doc) => doc.id !== uid);

    // 発行してから、メールや Google を結びつけた・消された、ということがある
    if (!(await isAnonymous(uid))) return undefined;

    tx.delete(pairingRef);
    tx.set(displays(groupId).doc(uid), {
      name:
        name || defaultDisplayName(others?.map((doc) => doc.data().name) ?? []),
      created_at: Timestamp.now(),
    });
    if (!existingBinding.exists) tx.create(binding.ref, binding.data);

    return uid;
  });

  if (!uid) {
    await recordFailure(failureRef);
    return { ok: false, reason: "code_not_found" };
  }

  return {
    ok: true,
    display: toDisplay(await displays(groupId).doc(uid).get()),
  };
};

const DEFAULT_NAME = /^ディスプレイ ([1-9]\d*)$/;

/** 名前に使われていない一番小さい番号で「ディスプレイ N」を作る */
export const defaultDisplayName = (names: string[]): string => {
  const used = new Set(
    names.flatMap((name) => {
      const match = DEFAULT_NAME.exec(name);
      return match ? [Number(match[1])] : [];
    }),
  );

  let n = 1;
  while (used.has(n)) n++;

  return `ディスプレイ ${n}`;
};

type Failure = schema.Doc<typeof schema.display_pairing_failures>;
type FailureRef = DocumentReference<Failure, Failure>;

const tooManyFailures = async (ref: FailureRef) => {
  const failure = (await ref.get()).data();

  return (
    failure !== undefined && isLive(failure) && failure.count >= FAILURE_LIMIT
  );
};

const recordFailure = (ref: FailureRef) =>
  firestore.runTransaction(async (tx) => {
    const failure = (await tx.get(ref)).data();

    if (failure !== undefined && isLive(failure)) {
      tx.update(ref, { count: FieldValue.increment(1) });
    } else {
      tx.set(ref, {
        count: 1,
        expires_at: Timestamp.fromMillis(Date.now() + FAILURE_WINDOW_MS),
      });
    }
  });

export const listDisplays = async (groupId: string): Promise<Display[]> => {
  const snapshot = await displays(groupId).orderBy("created_at", "desc").get();

  return snapshot.docs.map(toDisplay);
};

export const renameDisplay = async (params: {
  groupId: string;
  displayId: string;
  name: string;
}): Promise<Display | undefined> => {
  const ref = displays(params.groupId).doc(params.displayId);

  const updated = await firestore.runTransaction(async (tx) => {
    if (!(await tx.get(ref)).exists) return false;

    tx.update(ref, { name: params.name });
    return true;
  });

  return updated ? toDisplay(await ref.get()) : undefined;
};

/**
 * 外す。付与を先に消し、記録を後に消す（逆だと、付与だけ残って一覧に出ない端末ができる）。
 * ほかに付与が残っていない匿名アカウントは、アカウントごと消してサインインもできなくする。
 *
 * 別のグループへの登録と同時に走ると、登録直後のアカウントを消すことがある。その端末は
 * 登録し直せばよく、ロックを入れるほどの頻度ではない。
 */
export const removeDisplay = async (params: {
  groupId: string;
  displayId: string;
}): Promise<"removed" | "not_found"> => {
  const { groupId, displayId } = params;
  const ref = displays(groupId).doc(displayId);

  if (!(await ref.get()).exists) {
    return "not_found";
  }

  await revoke({
    principal: user(displayId),
    role: "roles/group.display",
    resource: group(groupId),
  });
  await ref.delete();

  // 外した端末のコードが残っていると、消したアカウントがまた登録されてしまう
  const issued = await pairings().where("uid", "==", displayId).get();
  await Promise.all(issued.docs.map((doc) => doc.ref.delete()));

  const remaining = await collection(schema.role_bindings)
    .where("subject", "==", subject(user(displayId)))
    .limit(1)
    .get();

  if (remaining.empty && (await isAnonymous(displayId))) {
    await auth.deleteUser(displayId).catch((err) => {
      // 同じ端末を2つのグループから同時に外すと、先に消えていることがある
      if (!isUserNotFound(err)) throw err;
    });
  }

  return "removed";
};

/** メールや Google と結びついていないアカウント。人のアカウントを消さないための確かめ */
const isAnonymous = async (uid: string): Promise<boolean> => {
  try {
    const record = await auth.getUser(uid);

    return (
      record.providerData.length === 0 && !record.email && !record.phoneNumber
    );
  } catch (err) {
    if (isUserNotFound(err)) return false;

    throw err;
  }
};

const isUserNotFound = (err: unknown): boolean =>
  typeof err === "object" &&
  err !== null &&
  "code" in err &&
  err.code === "auth/user-not-found";
