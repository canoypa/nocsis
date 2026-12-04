import type { UserRecord } from "firebase-admin/auth";
import { afterEach, beforeEach, describe, expect, it } from "vitest";

import { clearBindings, grantGroup } from "../../../tests/helpers/bindings.js";
import { type LoginResult, login } from "../../../tests/helpers/users.js";
import { auth, firestore } from "../../clients/firebase.js";
import { app } from "../../routes.js";

const GROUP_ID = "test_group_teachers";
const OTHER_GROUP_ID = "test_group_teachers_other";

type Teacher = { id: string; name: string };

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

const seedTeacher = (groupId: string, name: string) =>
  firestore
    .collection("classmates")
    .add({ group_id: groupId, role: "teacher", name });

const seedStudent = (groupId: string, stuNo: number) =>
  firestore.collection("classmates").add({
    group_id: groupId,
    role: "student",
    stuNo,
    name: `生徒 ${stuNo}`,
  });

afterEach(async () => {
  await clearBindings();
  await clear();
});

describe("先生", () => {
  let admin: UserRecord;
  let adminLogin: LoginResult;

  const path = `/api/v1/groups/${GROUP_ID}/teachers`;

  const list = async () => {
    const response = await request(path, adminLogin.idToken);
    expect(response.status).toBe(200);
    return ((await response.json()) as { items: Teacher[] }).items;
  };

  const loginAs = async (
    uid: string,
    role: Parameters<typeof grantGroup>[2],
  ) => {
    const user = await auth.createUser({ uid });
    await grantGroup(user.uid, GROUP_ID, role);
    return { user, idToken: (await login(user)).idToken };
  };

  beforeEach(async () => {
    admin = await auth.createUser({ uid: "test_teachers_admin" });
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
    it("グループの先生だけを名前の順に返す", async () => {
      await seedTeacher(GROUP_ID, "佐藤");
      await seedTeacher(GROUP_ID, "伊藤");
      await seedTeacher(OTHER_GROUP_ID, "別の先生");
      await seedStudent(GROUP_ID, 1);

      expect((await list()).map(({ name }) => name)).toEqual(
        ["佐藤", "伊藤"].toSorted(new Intl.Collator("ja").compare),
      );
    });

    it("名前の無い先生がいると、ほかの先生も返さず 500 を返す", async () => {
      await seedTeacher(GROUP_ID, "佐藤");
      await firestore
        .collection("classmates")
        .add({ group_id: GROUP_ID, role: "teacher" });

      const response = await request(path, adminLogin.idToken);

      expect(response.status).toBe(500);
    });

    it("member.read を持たない相手には 403 を返す", async () => {
      const { user, idToken } = await loginAs(
        "test_teachers_viewer",
        "roles/group.viewer",
      );

      expect((await request(path, idToken)).status).toBe(403);
      await auth.deleteUser(user.uid);
    });
  });

  describe("POST", () => {
    it("名前だけを持つ先生を加える", async () => {
      const response = await request(path, adminLogin.idToken, {
        method: "POST",
        body: { name: " 佐藤 " },
      });

      expect(response.status).toBe(201);
      const added = (await response.json()) as Teacher;
      expect(added.name).toBe("佐藤");
      expect(
        (await firestore.doc(`classmates/${added.id}`).get()).data(),
      ).toEqual({ group_id: GROUP_ID, role: "teacher", name: "佐藤" });
      expect(await list()).toEqual([added]);
    });

    it("空の名前と、51文字の名前は 400 を返す", async () => {
      for (const name of ["  ", "あ".repeat(51)]) {
        const response = await request(path, adminLogin.idToken, {
          method: "POST",
          body: { name },
        });
        expect(response.status).toBe(400);
      }
    });

    it("member.create を持たない相手には 403 を返す", async () => {
      const { user, idToken } = await loginAs(
        "test_teachers_display",
        "roles/group.display",
      );

      const response = await request(path, idToken, {
        method: "POST",
        body: { name: "佐藤" },
      });

      expect(response.status).toBe(403);
      await auth.deleteUser(user.uid);
    });
  });

  describe("PATCH", () => {
    const rename = (id: string, name: string) =>
      request(`${path}/${id}`, adminLogin.idToken, {
        method: "PATCH",
        body: { name },
      });

    it("名前を変える", async () => {
      const teacher = await seedTeacher(GROUP_ID, "佐藤");

      const response = await rename(teacher.id, "伊藤");

      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({ id: teacher.id, name: "伊藤" });
      expect(await list()).toEqual([{ id: teacher.id, name: "伊藤" }]);
    });

    it("名前の無い古い先生にも名前を付けられる", async () => {
      const teacher = await firestore
        .collection("classmates")
        .add({ group_id: GROUP_ID, role: "teacher" });

      expect((await rename(teacher.id, "佐藤")).status).toBe(200);
      expect(await list()).toEqual([{ id: teacher.id, name: "佐藤" }]);
    });

    it("生徒と、別のグループの先生は 404 を返す", async () => {
      const student = await seedStudent(GROUP_ID, 1);
      const other = await seedTeacher(OTHER_GROUP_ID, "別の先生");

      expect((await rename(student.id, "佐藤")).status).toBe(404);
      expect((await rename(other.id, "佐藤")).status).toBe(404);
      expect((await student.get()).get("name")).toBe("生徒 1");
    });
  });

  describe("削除", () => {
    const remove = (ids: string[]) =>
      request(`${path}/delete`, adminLogin.idToken, {
        method: "POST",
        body: { ids },
      });

    it("行と結びつけを消し、残りの先生を返す", async () => {
      const sato = await seedTeacher(GROUP_ID, "佐藤");
      const ito = await seedTeacher(GROUP_ID, "伊藤");
      await firestore.doc(`member_links/slack_${sato.id}`).set({
        group_id: GROUP_ID,
        member_id: sato.id,
        provider: "slack",
        external_id: "UT",
      });

      const response = await remove([sato.id]);

      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({
        items: [{ id: ito.id, name: "伊藤" }],
      });
      expect((await sato.get()).exists).toBe(false);
      expect(
        (await firestore.doc(`member_links/slack_${sato.id}`).get()).exists,
      ).toBe(false);
    });

    it("生徒や別のグループの先生が混じると、何も消さず 404 を返す", async () => {
      const sato = await seedTeacher(GROUP_ID, "佐藤");
      const student = await seedStudent(GROUP_ID, 1);
      const other = await seedTeacher(OTHER_GROUP_ID, "別の先生");

      expect((await remove([sato.id, student.id])).status).toBe(404);
      expect((await remove([sato.id, other.id])).status).toBe(404);
      expect((await sato.get()).exists).toBe(true);
      expect((await student.get()).exists).toBe(true);
    });

    it("member.delete を持たない相手には 403 を返す", async () => {
      const sato = await seedTeacher(GROUP_ID, "佐藤");
      const { user, idToken } = await loginAs(
        "test_teachers_display",
        "roles/group.display",
      );

      const response = await request(`${path}/delete`, idToken, {
        method: "POST",
        body: { ids: [sato.id] },
      });

      expect(response.status).toBe(403);
      await auth.deleteUser(user.uid);
    });
  });
});
