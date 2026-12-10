import assert from "node:assert";
import { createCipheriv, createDecipheriv, randomBytes } from "node:crypto";

import { collection } from "../firestore/collection.js";
import { type TokenProvider, tokens } from "../firestore/schema.js";
import { fetchSecretVersion } from "./secret_manager_service.js";

const KEY_SECRET = "TOKEN_ENCRYPTION_KEY";

const ALGORITHM = "aes-256-gcm";
const KEY_LENGTH = 32;
const IV_LENGTH = 12;
const AUTH_TAG_LENGTH = 16;

const tokenRef = (groupId: string, provider: TokenProvider) =>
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
export const storeIntegrationToken = async (
  groupId: string,
  provider: TokenProvider,
  { token, account }: { token: string; account: string },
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
    account,
  });
};

/** 置いたトークンを復号する。置いていなければ undefined */
export const readIntegrationToken = async (
  groupId: string,
  provider: TokenProvider,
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

/** 置いたトークンが属するアカウント。復号せずに読める。置いていなければ undefined */
export const integrationAccount = async (
  groupId: string,
  provider: TokenProvider,
) => (await tokenRef(groupId, provider).get()).data()?.account;

export const removeIntegrationToken = async (
  groupId: string,
  provider: TokenProvider,
) => {
  await tokenRef(groupId, provider).delete();
};
