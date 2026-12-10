import { randomBytes } from "node:crypto";

import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { firestore } from "../clients/firebase.js";
import { fetchSecretVersion } from "./secret_manager_service.js";
import {
  readIntegrationToken,
  removeIntegrationToken,
  storeIntegrationToken,
} from "./token_vault_service.js";

// Secret Manager を msw で返すと Firestore エミュレータ (gRPC) が止まるので、結果だけを差し替える
vi.mock("./secret_manager_service.js", () => ({
  fetchSecretVersion: vi.fn(),
}));

const GROUP_ID = "test_group_token_vault";
const OTHER_GROUP_ID = "test_group_token_vault_other";
const TOKEN = "xoxb-1234-5678-abcdef";

const tokenDoc = (groupId: string) =>
  firestore.doc(`groups/${groupId}/tokens/slack`);

/** バージョンごとの鍵。latest は一番大きいバージョン */
const useKeys = (keys: Record<string, Buffer>) => {
  vi.mocked(fetchSecretVersion).mockImplementation(async (_, version) => {
    const resolved =
      version === "latest"
        ? String(Math.max(...Object.keys(keys).map(Number)))
        : version;
    const key = keys[resolved];
    if (!key) throw new Error(`バージョン ${version} がありません`);
    return { version: resolved, value: Buffer.from(key.toString("base64")) };
  });
};

describe("利用者が登録したトークンの置き場", () => {
  const firstKey = randomBytes(32);

  beforeEach(() => {
    useKeys({ "1": firstKey });
  });

  afterEach(async () => {
    await tokenDoc(GROUP_ID).delete();
    await tokenDoc(OTHER_GROUP_ID).delete();
  });

  it("置いたトークンを読み出せる", async () => {
    await storeIntegrationToken(GROUP_ID, "slack", {
      token: TOKEN,
      account: "T0SAKURA",
    });

    await expect(readIntegrationToken(GROUP_ID, "slack")).resolves.toBe(TOKEN);
  });

  it("Firestore にトークンをそのまま書かない", async () => {
    await storeIntegrationToken(GROUP_ID, "slack", {
      token: TOKEN,
      account: "T0SAKURA",
    });

    const stored = (await tokenDoc(GROUP_ID).get()).data();
    expect(JSON.stringify(stored)).not.toContain(TOKEN);
    expect(Buffer.from(stored?.ciphertext).toString()).not.toContain(TOKEN);
  });

  it("置いていなければ undefined を返す", async () => {
    await expect(
      readIntegrationToken(GROUP_ID, "slack"),
    ).resolves.toBeUndefined();
  });

  it("別のグループの置き場に写した暗号文は読めない", async () => {
    await storeIntegrationToken(GROUP_ID, "slack", {
      token: TOKEN,
      account: "T0SAKURA",
    });
    const stored = (await tokenDoc(GROUP_ID).get()).data();
    await tokenDoc(OTHER_GROUP_ID).set(stored ?? {});

    await expect(
      readIntegrationToken(OTHER_GROUP_ID, "slack"),
    ).rejects.toThrow();
  });

  it("認証タグを短く書き換えた暗号文は読めない", async () => {
    await storeIntegrationToken(GROUP_ID, "slack", {
      token: TOKEN,
      account: "T0SAKURA",
    });
    const stored = (await tokenDoc(GROUP_ID).get()).data();
    await tokenDoc(GROUP_ID).update({
      auth_tag: Buffer.from(stored?.auth_tag).subarray(0, 4),
    });

    await expect(readIntegrationToken(GROUP_ID, "slack")).rejects.toThrow(
      "auth_tag の長さが違います",
    );
  });

  it("鍵を替えると新しいバージョンで置き、前のバージョンで置いたトークンも読める", async () => {
    await storeIntegrationToken(OTHER_GROUP_ID, "slack", {
      token: "xoxb-old",
      account: "T0SAKURA",
    });
    useKeys({ "1": firstKey, "2": randomBytes(32) });

    await storeIntegrationToken(GROUP_ID, "slack", {
      token: TOKEN,
      account: "T0SAKURA",
    });

    expect((await tokenDoc(GROUP_ID).get()).get("key_version")).toBe("2");
    await expect(readIntegrationToken(GROUP_ID, "slack")).resolves.toBe(TOKEN);
    await expect(readIntegrationToken(OTHER_GROUP_ID, "slack")).resolves.toBe(
      "xoxb-old",
    );
  });

  it("鍵が 32 バイトでなければ置かない", async () => {
    useKeys({ "1": randomBytes(16) });

    await expect(
      storeIntegrationToken(GROUP_ID, "slack", {
        token: TOKEN,
        account: "T0SAKURA",
      }),
    ).rejects.toThrow("32 バイトではありません");
    expect((await tokenDoc(GROUP_ID).get()).exists).toBe(false);
  });

  it("消したトークンは読めない", async () => {
    await storeIntegrationToken(GROUP_ID, "slack", {
      token: TOKEN,
      account: "T0SAKURA",
    });

    await removeIntegrationToken(GROUP_ID, "slack");

    await expect(
      readIntegrationToken(GROUP_ID, "slack"),
    ).resolves.toBeUndefined();
  });
});
