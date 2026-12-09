import assert from "node:assert";
import { createCipheriv, createDecipheriv, randomBytes } from "node:crypto";

import type { z } from "zod";

import { collection } from "../firestore/collection.js";
import { tokens } from "../firestore/schema.js";
import { fetchSecretVersion } from "./secret_manager_service.js";

/** 利用者が登録したトークンを暗号化する鍵。中身は 32 バイトの乱数を base64 にしたもの */
const KEY_SECRET = "TOKEN_ENCRYPTION_KEY";

const ALGORITHM = "aes-256-gcm";
const KEY_LENGTH = 32;
const IV_LENGTH = 12;
const AUTH_TAG_LENGTH = 16;

type Provider = z.infer<(typeof tokens)["id"]>;

const tokenRef = (groupId: string, provider: Provider) =>
  collection(tokens, { groupId }).doc(provider);

const keyOf = async (version: string) => {
  const secret = await fetchSecretVersion(KEY_SECRET, version);
  const key = Buffer.from(secret.value.toString(), "base64");
  assert(key.length === KEY_LENGTH, `${KEY_SECRET} が 32 バイトではありません`);
  return { version: secret.version, key };
};

/**
 * トークンを暗号化して置く。置き場のパスを AAD に入れ、別のグループの置き場に写した暗号文は復号できない
 */
export const storeToken = async (
  groupId: string,
  provider: Provider,
  token: string,
) => {
  const ref = tokenRef(groupId, provider);
  const { version, key } = await keyOf("latest");
  const iv = randomBytes(IV_LENGTH);
  const cipher = createCipheriv(ALGORITHM, key, iv, {
    authTagLength: AUTH_TAG_LENGTH,
  }).setAAD(Buffer.from(ref.path));
  const ciphertext = Buffer.concat([cipher.update(token), cipher.final()]);

  await ref.set({
    key_version: version,
    iv,
    ciphertext,
    auth_tag: cipher.getAuthTag(),
  });
};

/** 置いたトークンを復号する。置いていなければ undefined */
export const readToken = async (
  groupId: string,
  provider: Provider,
): Promise<string | undefined> => {
  const ref = tokenRef(groupId, provider);
  const doc = (await ref.get()).data();
  if (!doc) return undefined;

  // 短いタグを受け入れると、改ざんを見逃しやすくなる
  assert(doc.iv.length === IV_LENGTH, `${ref.path} の iv の長さが違います`);
  assert(
    doc.auth_tag.length === AUTH_TAG_LENGTH,
    `${ref.path} の auth_tag の長さが違います`,
  );
  const { key } = await keyOf(doc.key_version);
  const decipher = createDecipheriv(ALGORITHM, key, doc.iv, {
    authTagLength: AUTH_TAG_LENGTH,
  })
    .setAAD(Buffer.from(ref.path))
    .setAuthTag(doc.auth_tag);
  return Buffer.concat([
    decipher.update(doc.ciphertext),
    decipher.final(),
  ]).toString();
};

export const removeToken = async (groupId: string, provider: Provider) => {
  await tokenRef(groupId, provider).delete();
};
