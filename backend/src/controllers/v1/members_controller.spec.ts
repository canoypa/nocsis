import type { UserRecord } from "firebase-admin/auth";
import { DateTime } from "luxon";
import { afterEach, beforeEach, describe, expect, it } from "vitest";

import { clearBindings, grantGroup } from "../../../tests/helpers/bindings.js";
import { type LoginResult, login } from "../../../tests/helpers/users.js";
import { auth, firestore } from "../../clients/firebase.js";
import { AppConfig } from "../../config/app_config.js";
import { app } from "../../routes.js";

const GROUP_ID = "test_group_members";
const OTHER_GROUP_ID = "test_group_members_other";

type Member = { id: string; number: number; name: string };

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

const clearClassmates = async () => {
  for (const collection of ["classmates", "member_links"]) {
    const snapshot = await firestore.collection(collection).get();
    await Promise.all(snapshot.docs.map((doc) => doc.ref.delete()));
  }
};

const seedStudent = (groupId: string, stuNo: number, name: string) =>
  firestore.collection("classmates").add({
    group_id: groupId,
    role: "student",
    stuNo,
    name,
    slackUserId: `U${stuNo}`,
    email: `student${stuNo}@example.com`,
    joined_date: "2026-04-01",
  });

const seedLeftStudent = (groupId: string, name: string) =>
  firestore.collection("classmates").add({
    group_id: groupId,
    role: "student",
    name,
    left_date: "2026-04-01",
  });

const today = () => DateTime.now().setZone(AppConfig.TIMEZONE).toISODate();

afterEach(async () => {
  await clearBindings();
  await clearClassmates();
});

describe("生徒", () => {
  let admin: UserRecord;
  let adminLogin: LoginResult;

  const path = `/api/v1/groups/${GROUP_ID}/members`;

  const list = async () => {
    const response = await request(path, adminLogin.idToken);
    expect(response.status).toBe(200);
    return ((await response.json()) as { items: Member[] }).items;
  };

  const add = (names: unknown) =>
    request(path, adminLogin.idToken, { method: "POST", body: { names } });

  beforeEach(async () => {
    admin = await auth.createUser({ uid: "test_members_admin" });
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

  describe("GET", () => {
    it("グループの生徒だけを出席番号の順に返す", async () => {
      await seedStudent(GROUP_ID, 2, "生徒 二郎");
      await seedStudent(GROUP_ID, 1, "生徒 一郎");
      await seedStudent(OTHER_GROUP_ID, 1, "別の生徒");
      await seedLeftStudent(GROUP_ID, "抜けた 三郎");
      await firestore.collection("classmates").add({
        group_id: GROUP_ID,
        role: "teacher",
        name: "先生",
        slackUserId: "UT",
      });

      const members = await list();

      expect(members.map(({ number, name }) => ({ number, name }))).toEqual([
        { number: 1, name: "生徒 一郎" },
        { number: 2, name: "生徒 二郎" },
      ]);
    });

    it("member.read を持たない相手には 403 を返す", async () => {
      const viewer = await auth.createUser({ uid: "test_members_viewer" });
      const viewerLogin = await login(viewer);
      await grantGroup(viewer.uid, GROUP_ID, "roles/group.viewer");

      const response = await request(path, viewerLogin.idToken);

      expect(response.status).toBe(403);
      await auth.deleteUser(viewer.uid);
    });

    it("教室ディスプレイは読める", async () => {
      const display = await auth.createUser({ uid: "test_members_display" });
      const displayLogin = await login(display);
      await grantGroup(display.uid, GROUP_ID, "roles/group.display");

      const response = await request(path, displayLogin.idToken);

      expect(response.status).toBe(200);
      await auth.deleteUser(display.uid);
    });
  });

  describe("POST", () => {
    it("入った日に今日を書く", async () => {
      const before = today();
      const response = await add(["生徒 一郎"]);

      const { items } = (await response.json()) as { items: Member[] };
      const doc = await firestore.doc(`classmates/${items[0].id}`).get();
      expect([before, today()]).toContain(doc.get("joined_date"));
    });

    it("抜けた生徒がいても、今いる生徒の続きで振る", async () => {
      await seedStudent(GROUP_ID, 1, "生徒 一郎");
      await seedLeftStudent(GROUP_ID, "抜けた 二郎");

      const response = await add(["生徒 三郎"]);

      const { items } = (await response.json()) as { items: Member[] };
      expect(items.map(({ number }) => number)).toEqual([2]);
    });

    it("末尾の番号の続きで、名前の順に加える", async () => {
      await seedStudent(GROUP_ID, 1, "生徒 一郎");

      const response = await add([" 生徒 二郎 ", "生徒 三郎"]);

      expect(response.status).toBe(201);
      expect(
        (await list()).map(({ number, name }) => ({ number, name })),
      ).toEqual([
        { number: 1, name: "生徒 一郎" },
        { number: 2, name: "生徒 二郎" },
        { number: 3, name: "生徒 三郎" },
      ]);
    });

    it("生徒がいなければ 1 から振る", async () => {
      const response = await add(["生徒 一郎"]);

      expect(response.status).toBe(201);
      const { items } = (await response.json()) as { items: Member[] };
      expect(items.map(({ number }) => number)).toEqual([1]);
    });

    it("50文字までなら、絵文字でも受け付ける", async () => {
      expect((await add(["👨‍👩‍👧".repeat(50)])).status).toBe(201);
    });

    it.each([
      ["空の配列", []],
      ["空白だけの名前", ["  "]],
      ["51文字の名前", ["あ".repeat(51)]],
      ["結合文字を重ねて1文字に見せた長い名前", ["a" + "\u0301".repeat(500)]],
      ["101人", Array.from({ length: 101 }, (_, i) => `生徒 ${i}`)],
    ])("%sは 400 を返す", async (_, names) => {
      expect((await add(names)).status).toBe(400);
      expect(await list()).toEqual([]);
    });

    it("member.create を持たない相手には 403 を返す", async () => {
      const display = await auth.createUser({ uid: "test_members_display" });
      const displayLogin = await login(display);
      await grantGroup(display.uid, GROUP_ID, "roles/group.display");

      const response = await request(path, displayLogin.idToken, {
        method: "POST",
        body: { names: ["生徒 一郎"] },
      });

      expect(response.status).toBe(403);
      await auth.deleteUser(display.uid);
    });
  });

  describe("PATCH", () => {
    it("名前を変える", async () => {
      const ref = await seedStudent(GROUP_ID, 1, "生徒 一郎");

      const response = await request(`${path}/${ref.id}`, adminLogin.idToken, {
        method: "PATCH",
        body: { name: " 生徒 一子 " },
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({
        id: ref.id,
        number: 1,
        name: "生徒 一子",
      });
    });

    it("抜けた生徒は 404 を返す", async () => {
      const ref = await seedLeftStudent(GROUP_ID, "抜けた 一郎");

      const response = await request(`${path}/${ref.id}`, adminLogin.idToken, {
        method: "PATCH",
        body: { name: "書き換え" },
      });

      expect(response.status).toBe(404);
      expect((await ref.get()).get("name")).toBe("抜けた 一郎");
    });

    it("別のグループの生徒は 404 を返す", async () => {
      const ref = await seedStudent(OTHER_GROUP_ID, 1, "別の生徒");

      const response = await request(`${path}/${ref.id}`, adminLogin.idToken, {
        method: "PATCH",
        body: { name: "書き換え" },
      });

      expect(response.status).toBe(404);
      expect((await ref.get()).get("name")).toBe("別の生徒");
    });
  });

  describe("PATCH order", () => {
    const move = (
      moves: ({ id: string } & (
        | { after: string | null }
        | { before: string }
        | Record<string, unknown>
      ))[],
    ) =>
      request(`${path}/order`, adminLogin.idToken, {
        method: "PATCH",
        body: { moves },
      });

    const names = async () =>
      (await list()).map(({ number, name }) => `${number} ${name}`);

    const seedABCD = async () => {
      const a = await seedStudent(GROUP_ID, 1, "A");
      const b = await seedStudent(GROUP_ID, 2, "B");
      const c = await seedStudent(GROUP_ID, 3, "C");
      const d = await seedStudent(GROUP_ID, 4, "D");
      return { a, b, c, d };
    };

    it("前の人の後ろへ動かし、出席番号を振り直す", async () => {
      const { a, d } = await seedABCD();

      const response = await move([{ id: d.id, after: a.id }]);

      expect(response.status).toBe(200);
      expect(await names()).toEqual(["1 A", "2 D", "3 B", "4 C"]);
    });

    it("続けて動かすと、前の結果から動かす", async () => {
      const { a, c, d } = await seedABCD();

      await move([{ id: d.id, after: a.id }]);
      await move([{ id: c.id, after: a.id }]);

      expect(await names()).toEqual(["1 A", "2 C", "3 D", "4 B"]);
    });

    it("after が null なら先頭に置く", async () => {
      const { c } = await seedABCD();

      await move([{ id: c.id, after: null }]);

      expect(await names()).toEqual(["1 C", "2 A", "3 B", "4 D"]);
    });

    it("後ろの人の前へ動かし、出席番号を振り直す", async () => {
      const { b, d } = await seedABCD();

      const response = await move([{ id: d.id, before: b.id }]);

      expect(response.status).toBe(200);
      expect(await names()).toEqual(["1 A", "2 D", "3 B", "4 C"]);
    });

    it("先頭の人の前を指せば、先頭に置く", async () => {
      const { a, c } = await seedABCD();

      await move([{ id: c.id, before: a.id }]);

      expect(await names()).toEqual(["1 C", "2 A", "3 B", "4 D"]);
    });

    it("まとめて送った動きは順に当てる (入れ替え)", async () => {
      const { a, b, c } = await seedABCD();

      // A と C を入れ替える
      const response = await move([
        { id: c.id, after: null },
        { id: a.id, after: b.id },
      ]);

      expect(response.status).toBe(200);
      expect(await names()).toEqual(["1 C", "2 B", "3 A", "4 D"]);
    });

    it("ほかの人が足した生徒は、そのままの位置に残る", async () => {
      const { a, d } = await seedABCD();
      await seedStudent(GROUP_ID, 5, "E");

      await move([{ id: d.id, after: a.id }]);

      expect(await names()).toEqual(["1 A", "2 D", "3 B", "4 C", "5 E"]);
    });

    it("動かす生徒か前の生徒がいなければ、何も変えずに 409 を返す", async () => {
      const { a, d } = await seedABCD();
      const other = await seedStudent(OTHER_GROUP_ID, 1, "別");

      expect(
        (
          await move([
            { id: d.id, after: a.id },
            { id: a.id, after: other.id },
          ])
        ).status,
      ).toBe(409);
      expect((await move([{ id: other.id, after: null }])).status).toBe(409);
      expect(await names()).toEqual(["1 A", "2 B", "3 C", "4 D"]);
    });

    it("自分の前後に置こうとしたら 400 を返す", async () => {
      const { a } = await seedABCD();

      expect((await move([{ id: a.id, after: a.id }])).status).toBe(400);
      expect((await move([{ id: a.id, before: a.id }])).status).toBe(400);
      expect((await move([])).status).toBe(400);
    });

    it("after と before のどちらか1つでなければ 400 を返す", async () => {
      const { a, b, c } = await seedABCD();

      expect((await move([{ id: a.id }])).status).toBe(400);
      expect(
        (await move([{ id: a.id, after: b.id, before: c.id }])).status,
      ).toBe(400);
      expect(await names()).toEqual(["1 A", "2 B", "3 C", "4 D"]);
    });

    it("抜けた生徒は動かせず、前の生徒にもできない", async () => {
      const { a } = await seedABCD();
      const left = await seedLeftStudent(GROUP_ID, "抜けた 太郎");

      expect((await move([{ id: left.id, after: null }])).status).toBe(409);
      expect((await move([{ id: a.id, after: left.id }])).status).toBe(409);
      expect((await move([{ id: a.id, before: left.id }])).status).toBe(409);
    });
  });

  describe("POST delete", () => {
    const remove = (ids: string[]) =>
      request(`${path}/delete`, adminLogin.idToken, {
        method: "POST",
        body: { ids },
      });

    it("消したあと、残りを詰めて振り直す", async () => {
      await seedStudent(GROUP_ID, 1, "生徒 一郎");
      const two = await seedStudent(GROUP_ID, 2, "生徒 二郎");
      await seedStudent(GROUP_ID, 3, "生徒 三郎");
      const four = await seedStudent(GROUP_ID, 4, "生徒 四郎");

      const response = await remove([two.id, four.id]);

      expect(response.status).toBe(200);
      expect(
        (await list()).map(({ number, name }) => ({ number, name })),
      ).toEqual([
        { number: 1, name: "生徒 一郎" },
        { number: 2, name: "生徒 三郎" },
      ]);
    });

    it("行は残し、グループと在籍期間のほかは外して、抜けた日に今日を書く", async () => {
      const one = await seedStudent(GROUP_ID, 1, "生徒 一郎");

      const before = today();
      await remove([one.id]);

      const doc = await one.get();
      expect(doc.exists).toBe(true);
      const { left_date: leftDate, ...rest } = doc.data() ?? {};
      expect([before, today()]).toContain(leftDate);
      expect(rest).toEqual({
        group_id: GROUP_ID,
        role: "student",
        joined_date: "2026-04-01",
      });
    });

    it("消した生徒の、外のサービスとの結びつけを消す", async () => {
      const one = await seedStudent(GROUP_ID, 1, "生徒 一郎");
      const two = await seedStudent(GROUP_ID, 2, "生徒 二郎");
      const links = firestore.collection("member_links");
      for (const ref of [one, two]) {
        await links.doc(`slack_${ref.id}`).set({
          group_id: GROUP_ID,
          member_id: ref.id,
          provider: "slack",
          external_id: `U${ref.id}`,
        });
      }

      await remove([one.id]);

      expect((await links.doc(`slack_${one.id}`).get()).exists).toBe(false);
      expect((await links.doc(`slack_${two.id}`).get()).exists).toBe(true);
    });

    it("抜けた生徒は 404 を返し、抜けた日を書き換えない", async () => {
      const one = await seedLeftStudent(GROUP_ID, "抜けた 一郎");

      const response = await remove([one.id]);

      expect(response.status).toBe(404);
      expect((await one.get()).get("left_date")).toBe("2026-04-01");
    });

    it("グループにいない ID があれば、何も消さずに 404 を返す", async () => {
      const one = await seedStudent(GROUP_ID, 1, "生徒 一郎");
      const other = await seedStudent(OTHER_GROUP_ID, 1, "別の生徒");

      const response = await remove([one.id, other.id]);

      expect(response.status).toBe(404);
      expect((await list()).map(({ name }) => name)).toEqual(["生徒 一郎"]);
      expect((await other.get()).get("left_date")).toBeUndefined();
    });
  });
});
