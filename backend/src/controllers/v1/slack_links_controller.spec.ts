import type { UserRecord } from "firebase-admin/auth";
import { afterEach, beforeEach, describe, expect, it } from "vitest";

import { clearBindings, grantGroup } from "../../../tests/helpers/bindings.js";
import { type LoginResult, login } from "../../../tests/helpers/users.js";
import { auth, firestore } from "../../clients/firebase.js";
import { app } from "../../routes.js";
const GROUP_ID = "test_group_slack";
const OTHER_GROUP_ID = "test_group_slack_other";

type SlackLink = { memberId: string; slackUserId: string };

const request = (
  path: string,
  idToken: string,
  init: { method?: string; body?: unknown } = {},
) =>
  app.request(path, {
    method: init.method ?? "GET",
    headers: {
      Authorization: `Bearer ${idToken}`,
      Accept: "application/json",
      ...(init.body ? { "Content-Type": "application/json" } : {}),
    },
    body: init.body ? JSON.stringify(init.body) : undefined,
  });

const clear = async () => {
  for (const collection of ["classmates", "member_links"]) {
    const snapshot = await firestore.collection(collection).get();
    await Promise.all(snapshot.docs.map((doc) => doc.ref.delete()));
  }
};

const seedStudent = (
  groupId: string,
  stuNo: number,
  fields: Record<string, unknown> = {},
) =>
  firestore.collection("classmates").add({
    group_id: groupId,
    role: "student",
    stuNo,
    name: `生徒 ${stuNo}`,
    ...fields,
  });

afterEach(async () => {
  await clearBindings();
  await clear();
});

describe("Slack との結びつけ", () => {
  let admin: UserRecord;
  let adminLogin: LoginResult;

  const path = `/api/v1/groups/${GROUP_ID}/slack/links`;

  const list = async () => {
    const response = await request(path, adminLogin.idToken);
    expect(response.status).toBe(200);
    return ((await response.json()) as { items: SlackLink[] }).items;
  };

  const link = (memberId: string, slackUserId: unknown) =>
    request(`${path}/${memberId}`, adminLogin.idToken, {
      method: "PUT",
      body: { slackUserId },
    });

  const unlink = (memberId: string) =>
    request(`${path}/${memberId}`, adminLogin.idToken, { method: "DELETE" });

  beforeEach(async () => {
    admin = await auth.createUser({ uid: "test_slack_admin" });
    adminLogin = await login(admin);
    await firestore.doc(`groups/${GROUP_ID}`).set({ name: "教室" });
    await firestore.doc(`groups/${OTHER_GROUP_ID}`).set({ name: "別の教室" });
    await grantGroup(admin.uid, GROUP_ID);

    return async () => {
      await auth.deleteUser(admin.uid);
      await firestore.doc(`groups/${GROUP_ID}`).delete();
      await firestore.doc(`groups/${OTHER_GROUP_ID}`).delete();
    };
  });

  it("結びつけると一覧に出て、外すと消える", async () => {
    const one = await seedStudent(GROUP_ID, 1);
    await seedStudent(GROUP_ID, 2);

    const response = await link(one.id, "U01ABC");
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({
      memberId: one.id,
      slackUserId: "U01ABC",
    });
    expect(await list()).toEqual([{ memberId: one.id, slackUserId: "U01ABC" }]);

    expect((await unlink(one.id)).status).toBe(204);
    expect(await list()).toEqual([]);
  });

  it("結びつけはメンバーの外に置き、メンバーのドキュメントは変えない", async () => {
    const one = await seedStudent(GROUP_ID, 1);

    await link(one.id, "U01ABC");

    expect((await one.get()).get("slackUserId")).toBeUndefined();
    expect(
      (
        await firestore.collection("member_links").doc(`slack_${one.id}`).get()
      ).data(),
    ).toEqual({
      group_id: GROUP_ID,
      member_id: one.id,
      provider: "slack",
      external_id: "U01ABC",
    });
  });

  it("前の置き場 (classmates の slackUserId) も読み、外すと両方消す", async () => {
    const one = await seedStudent(GROUP_ID, 1, { slackUserId: "U0OLD" });

    expect(await list()).toEqual([{ memberId: one.id, slackUserId: "U0OLD" }]);

    await unlink(one.id);

    expect(await list()).toEqual([]);
    expect((await one.get()).get("slackUserId")).toBeUndefined();
  });

  it("抜けた生徒と、別のグループの生徒の結びつけは出さない", async () => {
    await seedStudent(GROUP_ID, 1, {
      left_date: "2026-04-01",
      slackUserId: "U0LEFT",
    });
    await seedStudent(OTHER_GROUP_ID, 1, { slackUserId: "U0OTHER" });

    expect(await list()).toEqual([]);
  });

  it("ほかの生徒が結びついている人には 409 を返す", async () => {
    const one = await seedStudent(GROUP_ID, 1, { slackUserId: "U01" });
    const two = await seedStudent(GROUP_ID, 2);

    expect((await link(two.id, "U01")).status).toBe(409);
    // 自分が今結びついている人なら、そのまま受け付ける
    expect((await link(one.id, "U01")).status).toBe(200);
  });

  it("先生にも結びつけられ、生徒と同じ人には結びつけられない", async () => {
    const student = await seedStudent(GROUP_ID, 1, { slackUserId: "U01" });
    const teacher = await firestore.collection("classmates").add({
      group_id: GROUP_ID,
      role: "teacher",
      name: "先生",
    });

    expect((await link(teacher.id, "U01")).status).toBe(409);
    expect((await link(teacher.id, "UT")).status).toBe(200);
    expect(await list()).toEqual(
      expect.arrayContaining([
        { memberId: student.id, slackUserId: "U01" },
        { memberId: teacher.id, slackUserId: "UT" },
      ]),
    );
  });

  it("形の違う Slack のメンバー ID は 400 を返す", async () => {
    const one = await seedStudent(GROUP_ID, 1);

    expect((await link(one.id, "taro")).status).toBe(400);
  });

  it("抜けた生徒と別のグループの生徒は 404 を返す", async () => {
    const left = await seedStudent(GROUP_ID, 1, { left_date: "2026-04-01" });
    const other = await seedStudent(OTHER_GROUP_ID, 1);

    expect((await link(left.id, "U01")).status).toBe(404);
    expect((await link(other.id, "U01")).status).toBe(404);
    expect((await unlink(other.id)).status).toBe(404);
  });

  it("member.update を持たない相手には 403 を返す", async () => {
    const display = await auth.createUser({ uid: "test_slack_display" });
    const displayLogin = await login(display);
    await grantGroup(display.uid, GROUP_ID, "roles/group.display");

    expect((await request(path, displayLogin.idToken)).status).toBe(403);
    await auth.deleteUser(display.uid);
  });
});
