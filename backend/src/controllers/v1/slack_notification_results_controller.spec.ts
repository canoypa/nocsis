import type { UserRecord } from "firebase-admin/auth";
import {
  afterEach,
  beforeEach,
  describe,
  expect,
  it,
  onTestFinished,
} from "vitest";

import { clearBindings, grantGroup } from "../../../tests/helpers/bindings.js";
import { type LoginResult, login } from "../../../tests/helpers/users.js";
import { auth, firestore } from "../../clients/firebase.js";
import { app } from "../../routes.js";
import { recordNotificationResult } from "../../services/notification_result_service.js";

const GROUP_ID = "test_group_slack_results";

afterEach(async () => {
  await clearBindings();
});

describe("Slack の通知を送った結果", () => {
  let admin: UserRecord;
  let adminLogin: LoginResult;

  const path = `/api/v1/groups/${GROUP_ID}/slack/notification-results`;

  const read = (idToken = adminLogin.idToken) =>
    app.request(path, {
      headers: {
        Authorization: `Bearer ${idToken}`,
        Accept: "application/json",
      },
    });

  beforeEach(async () => {
    admin = await auth.createUser({ uid: "test_slack_results_admin" });
    adminLogin = await login(admin);
    await firestore.doc(`groups/${GROUP_ID}`).set({ name: "教室" });
    await grantGroup(admin.uid, GROUP_ID);

    return async () => {
      await auth.deleteUser(admin.uid);
      const results = await firestore
        .collection(`groups/${GROUP_ID}/notification_results`)
        .get();
      for (const doc of results.docs) await doc.ref.delete();
      for (const id of ["results_A", "results_B", "results_C"]) {
        await firestore.doc(`classmates/${id}`).delete();
      }
      await firestore.doc(`groups/${GROUP_ID}`).delete();
    };
  });

  it("まだ送っていなければ、どちらも返さない", async () => {
    const response = await read();

    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({});
  });

  it("イベントの通知の結果を、送り先のチャンネルとともに返す", async () => {
    await recordNotificationResult(GROUP_ID, "events", {
      date: "2026-12-11",
      failed: true,
      reason: "archived",
      channel_id: "C0GENERAL",
    });

    expect(await (await read()).json()).toEqual({
      events: {
        date: "2026-12-11",
        failed: true,
        reason: "archived",
        channelId: "C0GENERAL",
      },
    });
  });

  it("日直の通知で送れなかった相手を、名前とともに返す。名前の無いメンバーは null", async () => {
    await firestore.doc("classmates/results_A").set({
      group_id: GROUP_ID,
      role: "student",
      stuNo: 1,
      name: "テスト 一郎",
    });
    // 抜けた生徒は名前を消してある
    await firestore.doc("classmates/results_B").set({
      group_id: GROUP_ID,
      role: "student",
      left_date: "2026-12-01",
    });
    await recordNotificationResult(GROUP_ID, "dayduty", {
      date: "2026-12-11",
      failed: true,
      reason: "cannot_dm",
      // results_C は消したメンバー
      failed_member_ids: ["results_A", "results_B", "results_C"],
    });

    expect(await (await read()).json()).toEqual({
      dayduty: {
        date: "2026-12-11",
        failed: true,
        reason: "cannot_dm",
        failedMembers: [
          { id: "results_A", name: "テスト 一郎" },
          { id: "results_B", name: null },
          { id: "results_C", name: null },
        ],
      },
    });
  });

  it("ほかのグループのメンバーの名前は返さない", async () => {
    await firestore.doc("classmates/results_A").set({
      group_id: "another_group",
      role: "teacher",
      name: "テスト 二郎",
    });
    await recordNotificationResult(GROUP_ID, "dayduty", {
      date: "2026-12-11",
      failed: true,
      reason: "cannot_dm",
      failed_member_ids: ["results_A"],
    });

    const body = await (await read()).json();

    expect(body.dayduty.failedMembers).toEqual([
      { id: "results_A", name: null },
    ]);
  });

  it("group.update を持たない相手には 403 を返す", async () => {
    const display = await auth.createUser({
      uid: "test_slack_results_display",
    });
    onTestFinished(() => auth.deleteUser(display.uid));
    const displayLogin = await login(display);
    await grantGroup(display.uid, GROUP_ID, "roles/group.display");

    expect((await read(displayLogin.idToken)).status).toBe(403);
  });
});
