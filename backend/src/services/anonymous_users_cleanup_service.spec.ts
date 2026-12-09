import { Timestamp } from "firebase-admin/firestore";
import { DateTime } from "luxon";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { auth, firestore } from "../clients/firebase.js";
import { cleanupAnonymousUsers } from "./anonymous_users_cleanup_service.js";

const at = (iso: string) => {
  const date = DateTime.fromISO(iso);
  if (!date.isValid) throw new Error(`無効な日付です: ${iso}`);
  return date;
};
const NOW = at("2026-11-21T03:00:00+09:00");

const EMULATOR = `http://${process.env.FIREBASE_AUTH_EMULATOR_HOST}/identitytoolkit.googleapis.com/v1`;
const PROJECT_ID = process.env.GCLOUD_PROJECT ?? "demo-nocsis";

/** 匿名でサインインし（トークンの更新時刻が今になる）、サインインの時刻だけを古くする */
const signInLongAgoButRefreshedNow = async (): Promise<string> => {
  const { localId } = (await (
    await fetch(`${EMULATOR}/accounts:signUp?key=fake`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: "{}",
    })
  ).json()) as { localId: string };

  await fetch(`${EMULATOR}/projects/${PROJECT_ID}/accounts:update`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Authorization: "Bearer owner",
    },
    body: JSON.stringify({
      localId,
      createdAt: "1000000000000",
      lastLoginAt: "1000000000000",
    }),
  });

  return localId;
};

const exists = async (uid: string) =>
  auth
    .getUser(uid)
    .then(() => true)
    .catch(() => false);

describe("cleanupAnonymousUsers", () => {
  beforeEach(async () => {
    const usedAt = (days: number) =>
      NOW.minus({ days }).toJSDate().toUTCString();

    await auth.importUsers([
      {
        uid: "stale_display",
        metadata: { creationTime: usedAt(60), lastSignInTime: usedAt(31) },
      },
      {
        uid: "active_display",
        metadata: { creationTime: usedAt(60), lastSignInTime: usedAt(29) },
      },
      {
        uid: "stale_person",
        email: "person@example.com",
        metadata: { creationTime: usedAt(60), lastSignInTime: usedAt(31) },
      },
    ]);

    await firestore
      .doc("groups/test_group_cleanup/displays/stale_display")
      .set({
        name: "1年1組 黒板横",
        created_at: Timestamp.now(),
      });
    await firestore.doc("role_bindings/cleanup_b1").set({
      subject: "user:stale_display",
      role: "roles/group.display",
      resource: "group:test_group_cleanup",
    });
    await firestore.doc("role_bindings/cleanup_b2").set({
      subject: "user:active_display",
      role: "roles/group.display",
      resource: "group:test_group_cleanup",
    });
  });

  afterEach(async () => {
    await auth
      .deleteUsers(["stale_display", "active_display", "stale_person"])
      .catch(() => {});
    await firestore
      .doc("groups/test_group_cleanup/displays/stale_display")
      .delete();
    await firestore.doc("role_bindings/cleanup_b1").delete();
    await firestore.doc("role_bindings/cleanup_b2").delete();
  });

  it("30日以上使われていない匿名アカウントだけを消すこと", async () => {
    await cleanupAnonymousUsers(NOW);

    expect(await exists("stale_display")).toBe(false);
    expect(await exists("active_display")).toBe(true);
    expect(await exists("stale_person")).toBe(true);
  });

  it("サインインが古くても、トークンを更新し続けている端末は消さないこと", async () => {
    const uid = await signInLongAgoButRefreshedNow();

    await cleanupAnonymousUsers(DateTime.now());

    expect(await exists(uid)).toBe(true);
    await auth.deleteUser(uid);
  });

  it("消したアカウントの付与を外し、教室ディスプレイを解除済みにすること", async () => {
    await cleanupAnonymousUsers(NOW);

    expect((await firestore.doc("role_bindings/cleanup_b1").get()).exists).toBe(
      false,
    );
    expect((await firestore.doc("role_bindings/cleanup_b2").get()).exists).toBe(
      true,
    );

    const display = await firestore
      .doc("groups/test_group_cleanup/displays/stale_display")
      .get();
    expect((display.get("removed_at") as Timestamp).toMillis()).toBe(
      NOW.toMillis(),
    );
  });

  it("付与を外せなかったアカウントは消さずに残し、失敗として返すこと", async () => {
    // エミュレータではトランザクションを失敗させられない
    vi.spyOn(firestore, "runTransaction").mockRejectedValueOnce(
      new Error("Firestore が落ちている"),
    );

    await expect(cleanupAnonymousUsers(NOW)).rejects.toThrow(
      "消せなかった匿名アカウントが 1 件あります",
    );
    expect(await exists("stale_display")).toBe(true);
  });
});
