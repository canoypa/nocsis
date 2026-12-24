import type { UserRecord } from "firebase-admin/auth";
import { DateTime } from "luxon";
import {
  afterEach,
  beforeEach,
  describe,
  expect,
  it,
  onTestFinished,
} from "vitest";

import { clearBindings, grantGroup } from "../../../tests/helpers/bindings.js";
import type { LoginResult } from "../../../tests/helpers/users.js";
import { login } from "../../../tests/helpers/users.js";
import { weatherPoint } from "../../../tests/helpers/weather_point.js";
import { auth, firestore } from "../../clients/firebase.js";
import { app } from "../../routes.js";

afterEach(clearBindings);

describe("Dayduty Controller", () => {
  let user: UserRecord;
  let loginResult: LoginResult;

  beforeEach(async () => {
    user = await auth.createUser({ uid: "test_user_1" });
    loginResult = await login(user);

    await firestore.collection("groups").doc("test_group_1").set({
      name: "Test Group",
      classes_calendar_id: "",
      events_calendar_id: "",
      slack_event_channel_id: "",
      weather_point: weatherPoint,
    });

    await grantGroup(user.uid, "test_group_1");

    await firestore.collection("classmates").doc("student_1").set({
      group_id: "test_group_1",
      role: "student",
      stuNo: 1,
      name: "Test Student",
      email: "student@example.com",
    });

    return async () => {
      await auth.deleteUser(user.uid);
      await firestore.collection("groups").doc("test_group_1").delete();

      const classmatesSnapshot = await firestore
        .collection("classmates")
        .where("group_id", "==", "test_group_1")
        .get();

      const batch = firestore.batch();
      for (const doc of classmatesSnapshot.docs) {
        batch.delete(doc.ref);
      }
      await batch.commit();
    };
  });

  describe("GET /:groupId/dayduty", () => {
    it("認証なしでは401が返されること", async () => {
      const response = await app.request(
        "/api/v1/groups/test_group_1/dayduty",
        {
          method: "GET",
        },
      );

      expect(response.status).toBe(401);
    });

    describe("グループが存在しない場合", () => {
      it("404が返されること", async () => {
        const response = await app.request(
          "/api/v1/groups/non_existent_group/dayduty",
          {
            method: "GET",
            headers: {
              Authorization: `Bearer ${loginResult.idToken}`,
            },
          },
        );

        expect(response.status).toBe(404);
      });
    });

    describe("付与が残ったまま、グループが消えている場合", () => {
      it("404が返されること", async () => {
        await firestore.collection("groups").doc("test_group_1").delete();

        const response = await app.request(
          "/api/v1/groups/test_group_1/dayduty",
          {
            method: "GET",
            headers: {
              Authorization: `Bearer ${loginResult.idToken}`,
            },
          },
        );

        expect(response.status).toBe(404);
      });
    });

    describe("グループに参加していない場合", () => {
      it("グループがあることを明かさず、404が返されること", async () => {
        const unauthorizedUser = await auth.createUser({
          uid: `test_user_2_${Date.now()}`,
        });
        const unauthorizedLoginResult = await login(unauthorizedUser);

        const response = await app.request(
          "/api/v1/groups/test_group_1/dayduty",
          {
            method: "GET",
            headers: {
              Authorization: `Bearer ${unauthorizedLoginResult.idToken}`,
            },
          },
        );

        expect(response.status).toBe(404);

        await auth.deleteUser(unauthorizedUser.uid);
      });
    });

    describe("メンバーを見る権限が無いロールの場合", () => {
      it("403が返されること", async () => {
        const viewer = await auth.createUser({
          uid: `test_viewer_${Date.now()}`,
        });
        const viewerLogin = await login(viewer);
        await grantGroup(viewer.uid, "test_group_1", "roles/group.viewer");

        const response = await app.request(
          "/api/v1/groups/test_group_1/dayduty",
          {
            method: "GET",
            headers: {
              Authorization: `Bearer ${viewerLogin.idToken}`,
            },
          },
        );

        expect(response.status).toBe(403);

        await auth.deleteUser(viewer.uid);
      });
    });

    describe("学生が存在しない場合", () => {
      it("誰もいない日直が返されること", async () => {
        await firestore.collection("groups").doc("test_group_3").set({
          name: "Test Group No Students",
          classes_calendar_id: "",
          events_calendar_id: "",
          slack_event_channel_id: "",
          weather_point: weatherPoint,
        });

        await grantGroup(user.uid, "test_group_3");

        const response = await app.request(
          "/api/v1/groups/test_group_3/dayduty",
          {
            method: "GET",
            headers: {
              Authorization: `Bearer ${loginResult.idToken}`,
            },
          },
        );

        expect(response.status).toBe(200);
        expect(await response.json()).toEqual({ name: "", members: [] });

        await firestore.collection("groups").doc("test_group_3").delete();
      });
    });

    describe("日直のない日の場合", () => {
      it("誰もいない日直が返されること", async () => {
        const rule = await firestore
          .collection("groups")
          .doc("test_group_1")
          .collection("dayduty_rules")
          .add({ enabled: true, recurrence: "RRULE:FREQ=DAILY" });

        const response = await app.request(
          "/api/v1/groups/test_group_1/dayduty",
          {
            method: "GET",
            headers: {
              Authorization: `Bearer ${loginResult.idToken}`,
            },
          },
        );

        expect(response.status).toBe(200);
        expect(await response.json()).toEqual({ name: "", members: [] });

        await rule.delete();
      });
    });

    describe("不正な日付フォーマットの場合", () => {
      it("400が返されること", async () => {
        const response = await app.request(
          "/api/v1/groups/test_group_1/dayduty?date=invalid-date",
          {
            method: "GET",
            headers: {
              Authorization: `Bearer ${loginResult.idToken}`,
            },
          },
        );

        expect(response.status).toBe(400);
      });
    });

    describe("日付を指定した場合", () => {
      it("指定した日の日直情報が取得できること", async () => {
        const response = await app.request(
          "/api/v1/groups/test_group_1/dayduty?date=2099-01-01T00:00:00%2B09:00",
          {
            method: "GET",
            headers: {
              Authorization: `Bearer ${loginResult.idToken}`,
            },
          },
        );

        expect(response.status).toBe(200);
        const json = await response.json();
        expect(json).toEqual({
          name: "Test Student",
          members: [{ id: "student_1", name: "Test Student" }],
        });
      });
    });

    describe("日付を省略した場合", () => {
      it("今日の日直情報が取得できること", async () => {
        const response = await app.request(
          "/api/v1/groups/test_group_1/dayduty",
          {
            method: "GET",
            headers: {
              Authorization: `Bearer ${loginResult.idToken}`,
            },
          },
        );

        expect(response.status).toBe(200);
        const json = await response.json();
        expect(json).toEqual({
          name: "Test Student",
          members: [{ id: "student_1", name: "Test Student" }],
        });
      });
    });
  });

  describe("GET /:groupId/dayduty/days", () => {
    const today = DateTime.now().setZone("Asia/Tokyo");
    const day = (days: number) => today.plus({ days }).toISODate();
    const range = (from: number, to: number) =>
      `from=${day(from)}&to=${day(to)}`;

    const get = (query: string, idToken?: string) =>
      app.request(`/api/v1/groups/test_group_1/dayduty/days?${query}`, {
        method: "GET",
        headers: idToken ? { Authorization: `Bearer ${idToken}` } : {},
      });

    it("認証なしでは401が返されること", async () => {
      const response = await get(range(1, 3));

      expect(response.status).toBe(401);
    });

    it("グループが存在しないと404が返されること", async () => {
      const response = await app.request(
        `/api/v1/groups/non_existent_group/dayduty/days?${range(1, 3)}`,
        {
          method: "GET",
          headers: { Authorization: `Bearer ${loginResult.idToken}` },
        },
      );

      expect(response.status).toBe(404);
    });

    it("付与が残ったままグループが消えていると404が返されること", async () => {
      await firestore.collection("groups").doc("test_group_1").delete();

      const response = await get(range(1, 3), loginResult.idToken);

      expect(response.status).toBe(404);
    });

    it("グループに参加していないと、グループがあることを明かさず404が返されること", async () => {
      const outsider = await auth.createUser({
        uid: `test_outsider_${Date.now()}`,
      });
      onTestFinished(() => auth.deleteUser(outsider.uid));
      const outsiderLogin = await login(outsider);

      const response = await get(range(1, 3), outsiderLogin.idToken);

      expect(response.status).toBe(404);
    });

    it("メンバーを見る権限が無いロールでは403が返されること", async () => {
      const viewer = await auth.createUser({
        uid: `test_viewer_${Date.now()}`,
      });
      onTestFinished(() => auth.deleteUser(viewer.uid));
      const viewerLogin = await login(viewer);
      await grantGroup(viewer.uid, "test_group_1", "roles/group.viewer");

      const response = await get(range(1, 3), viewerLogin.idToken);

      expect(response.status).toBe(403);
    });

    it.each([
      [
        "日付の形が違う",
        () => `from=${today.toFormat("yyyy/MM/dd")}&to=${day(3)}`,
      ],
      ["to がない", () => `from=${day(1)}`],
      ["to が from より前", () => range(3, 1)],
      ["101日分", () => range(1, 101)],
      ["to が今日から367日先", () => range(300, 367)],
    ])("%sと400が返されること", async (_, query) => {
      const response = await get(query(), loginResult.idToken);

      expect(response.status).toBe(400);
    });

    it("from から to まで、日ごとに日直が返されること", async () => {
      await firestore.collection("classmates").doc("student_2").set({
        group_id: "test_group_1",
        role: "student",
        stuNo: 2,
        name: "Second Student",
        email: "second@example.com",
      });

      const response = await get(range(1, 3), loginResult.idToken);

      expect(response.status).toBe(200);
      const json = (await response.json()) as {
        days: { date: string; members: { id: string; name: string }[] }[];
      };
      expect(json.days.map(({ date }) => date)).toEqual([
        day(1),
        day(2),
        day(3),
      ]);
      for (const { members } of json.days) expect(members).toHaveLength(1);
      // 2人を1日ずつ交互に回す
      const [first, second, third] = json.days.map(
        ({ members }) => members[0].id,
      );
      expect(first).not.toBe(second);
      expect(third).toBe(first);
    });

    it("今日から366日先まで、100日分までは返されること", async () => {
      const response = await get(range(267, 366), loginResult.idToken);

      expect(response.status).toBe(200);
      const json = (await response.json()) as { days: unknown[] };
      expect(json.days).toHaveLength(100);
    });
  });

  describe("GET /:groupId/dayduty/schedule", () => {
    // 日付の境目をまたいで流れても、backend が読む今日とそろうよう、使うたびに読む
    const day = (days: number) =>
      DateTime.now().setZone("Asia/Tokyo").plus({ days }).toISODate() as string;

    const get = (query: string, idToken?: string) =>
      app.request(`/api/v1/groups/test_group_1/dayduty/schedule?${query}`, {
        method: "GET",
        headers: idToken ? { Authorization: `Bearer ${idToken}` } : {},
      });

    /** 今日の from 日後から count 日間を、日直のない日にする */
    const noDuty = (from: number, count: number) =>
      firestore
        .collection("groups/test_group_1/dayduty_rules")
        .add({
          enabled: true,
          start: { date: day(from) },
          end: { date: day(from + count) },
        });

    const rowsOf = async (count: number) => {
      const response = await get(`count=${count}`, loginResult.idToken);
      expect(response.status).toBe(200);
      return (
        (await response.json()) as {
          rows: {
            days: {
              date: string;
              members: { id: string }[];
              if_added?: { id: string };
            }[];
            open_ended: boolean;
          }[];
        }
      ).rows;
    };

    /** 行ごとの、最初の日と最後の日 */
    const rangesOf = (rows: Awaited<ReturnType<typeof rowsOf>>) =>
      rows.map(({ days }) => [days[0].date, days[days.length - 1].date]);

    beforeEach(() => async () => {
      for (const sub of ["dayduty_records", "dayduty_rules"]) {
        await firestore.recursiveDelete(
          firestore.collection(`groups/test_group_1/${sub}`),
        );
      }
    });

    it("認証なしでは401が返されること", async () => {
      const response = await get("count=14");

      expect(response.status).toBe(401);
    });

    it("グループに参加していないと、グループがあることを明かさず404が返されること", async () => {
      const outsider = await auth.createUser({
        uid: `test_outsider_${Date.now()}`,
      });
      onTestFinished(() => auth.deleteUser(outsider.uid));
      const outsiderLogin = await login(outsider);

      const response = await get("count=14", outsiderLogin.idToken);

      expect(response.status).toBe(404);
    });

    it("付与が残ったままグループが消えていると404が返されること", async () => {
      await firestore.collection("groups").doc("test_group_1").delete();

      const response = await get("count=14", loginResult.idToken);

      expect(response.status).toBe(404);
    });

    it("メンバーを見る権限が無いロールでは403が返されること", async () => {
      const viewer = await auth.createUser({
        uid: `test_viewer_${Date.now()}`,
      });
      onTestFinished(() => auth.deleteUser(viewer.uid));
      const viewerLogin = await login(viewer);
      await grantGroup(viewer.uid, "test_group_1", "roles/group.viewer");

      const response = await get("count=14", viewerLogin.idToken);

      expect(response.status).toBe(403);
    });

    it.each(["", "count=0", "count=32", "count=1.5", "count=a"])(
      "「%s」では400が返されること",
      async (query) => {
        const response = await get(query, loginResult.idToken);

        expect(response.status).toBe(400);
      },
    );

    it("今日から count 日分が、1日1行で返されること", async () => {
      const rows = await rowsOf(3);

      expect(rangesOf(rows)).toEqual([
        [day(0), day(0)],
        [day(1), day(1)],
        [day(2), day(2)],
      ]);
      expect(rows.map(({ days }) => days[0].members)).toEqual([
        [expect.objectContaining({ id: "student_1" })],
        [expect.objectContaining({ id: "student_1" })],
        [expect.objectContaining({ id: "student_1" })],
      ]);
    });

    it("6日続く日直のない日の決まりは、1日ずつ数えて返されること", async () => {
      await noDuty(1, 6);

      const rows = await rowsOf(8);

      expect(rows.map(({ days }) => days.length)).toEqual(Array(8).fill(1));
      expect(rows.at(-1)?.days[0].date).toBe(day(7));
    });

    it("7日続く日直のない日の決まりは1行に折り畳み、それを除いて count 日分が返されること", async () => {
      await noDuty(1, 7);

      const rows = await rowsOf(3);

      expect(rangesOf(rows)).toEqual([
        [day(0), day(0)],
        [day(1), day(7)],
        [day(8), day(8)],
        [day(9), day(9)],
      ]);
      expect(rows.map((row) => row.open_ended)).toEqual(Array(4).fill(false));
      // 折り畳んだ行の中の日にも、日直を追加できる
      expect(rows[1].days.map((d) => d.if_added?.id)).toEqual(
        Array(7).fill("student_1"),
      );
    });

    it("続けて並ぶ決まりは、長いものだけを決まりごとに折り畳んで返されること", async () => {
      await noDuty(1, 7);
      await noDuty(8, 8);
      await noDuty(16, 2);

      expect(rangesOf(await rowsOf(4))).toEqual([
        [day(0), day(0)],
        [day(1), day(7)],
        [day(8), day(15)],
        [day(16), day(16)],
        [day(17), day(17)],
        [day(18), day(18)],
      ]);
    });

    it("休みの途中では、残りが7日より短くても折り畳んで返されること", async () => {
      await noDuty(-3, 7);

      expect(rangesOf(await rowsOf(2))).toEqual([
        [day(0), day(3)],
        [day(4), day(4)],
        [day(5), day(5)],
      ]);
    });

    it("休みの最後の1日も、日数に数えずに返されること", async () => {
      await noDuty(-6, 7);

      expect(rangesOf(await rowsOf(2))).toEqual([
        [day(0), day(0)],
        [day(1), day(1)],
        [day(2), day(2)],
      ]);
    });

    it("最後の日から始まる長い休みは、次の日直がそろっていれば返されないこと", async () => {
      await noDuty(3, 30);

      expect(rangesOf(await rowsOf(3))).toEqual([
        [day(0), day(0)],
        [day(1), day(1)],
        [day(2), day(2)],
      ]);
    });

    it("100日を超える休みでも、その先まで count 日分が返されること", async () => {
      await noDuty(1, 200);

      expect(rangesOf(await rowsOf(3))).toEqual([
        [day(0), day(0)],
        [day(1), day(200)],
        [day(201), day(201)],
        [day(202), day(202)],
      ]);
    });

    describe("休みの中の日に日直を追加したとき", () => {
      const addDuty = async (days: number) => {
        const response = await app.request(
          "/api/v1/groups/test_group_1/dayduty/additions",
          {
            method: "POST",
            headers: {
              "Content-Type": "application/json",
              Authorization: `Bearer ${loginResult.idToken}`,
            },
            body: JSON.stringify({ date: day(days) }),
          },
        );
        expect(response.status).toBe(201);
      };

      it("その前後をそれぞれ折り畳んで返されること", async () => {
        await noDuty(1, 14);
        await addDuty(9);

        expect(rangesOf(await rowsOf(2))).toEqual([
          [day(0), day(0)],
          [day(1), day(8)],
          [day(9), day(9)],
          [day(10), day(14)],
          [day(15), day(15)],
        ]);
      });

      it("追加した日が続いても、休みの残りとその先まで返されること", async () => {
        await noDuty(1, 14);
        await addDuty(2);
        await addDuty(3);

        expect(rangesOf(await rowsOf(2))).toEqual([
          [day(0), day(0)],
          [day(1), day(1)],
          [day(2), day(2)],
          [day(3), day(3)],
          [day(4), day(14)],
          [day(15), day(15)],
        ]);
      });
    });

    it("日直のない日がいつまでも続けば、366日先までで止め、終わりが分からないと返されること", async () => {
      await noDuty(1, 1000);

      const rows = await rowsOf(3);

      expect(rangesOf(rows)).toEqual([
        [day(0), day(0)],
        [day(1), day(366)],
      ]);
      expect(rows.map((row) => row.open_ended)).toEqual([false, true]);
    });
  });

  describe("日直の変更", () => {
    // 日付の境目をまたいで流れても、backend が読む今日とそろうよう、使うたびに読む
    const day = (days: number) =>
      DateTime.now().setZone("Asia/Tokyo").plus({ days }).toISODate();

    const post = (
      change: "skips" | "swaps" | "additions",
      body: unknown,
      idToken?: string,
    ) =>
      app.request(`/api/v1/groups/test_group_1/dayduty/${change}`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          ...(idToken ? { Authorization: `Bearer ${idToken}` } : {}),
        },
        body: JSON.stringify(body),
      });
    const remove = (id: string, idToken?: string) =>
      app.request(`/api/v1/groups/test_group_1/dayduty/records/${id}`, {
        method: "DELETE",
        headers: idToken ? { Authorization: `Bearer ${idToken}` } : {},
      });
    const getDays = async (from: number, to: number) => {
      const response = await app.request(
        `/api/v1/groups/test_group_1/dayduty/days?from=${day(from)}&to=${day(to)}`,
        { headers: { Authorization: `Bearer ${loginResult.idToken}` } },
      );
      return (
        (await response.json()) as {
          days: {
            date: string;
            members: {
              id: string;
              if_skipped?: { id: string } | null;
            }[];
            events: {
              kind: string;
              members: { id: string }[];
              result?: { id: string };
              record_id?: string;
            }[];
          }[];
        }
      ).days;
    };

    beforeEach(async () => {
      await firestore.collection("classmates").doc("student_2").set({
        group_id: "test_group_1",
        role: "student",
        stuNo: 2,
        name: "Second Student",
        email: "second@example.com",
      });
      return async () => {
        for (const sub of [
          "dayduty_records",
          "dayduty_days",
          "dayduty_members",
        ]) {
          const docs = await firestore
            .collection(`groups/test_group_1/${sub}`)
            .get();
          await Promise.all(docs.docs.map((doc) => doc.ref.delete()));
        }
      };
    });

    it("飛ばすと201が返され、その日の日直が替わり、取り消せること", async () => {
      const [before] = await getDays(1, 1);
      const skipped = before.members[0].id;

      const response = await post(
        "skips",
        { date: day(1), member: skipped },
        loginResult.idToken,
      );

      expect(response.status).toBe(201);
      const { id } = (await response.json()) as { id: string };
      const [after] = await getDays(1, 1);
      expect(after.members[0].id).not.toBe(skipped);
      expect(after.events).toEqual([
        expect.objectContaining({
          kind: "skip",
          members: [expect.objectContaining({ id: skipped })],
          record_id: id,
        }),
      ]);

      const removed = await remove(id, loginResult.idToken);

      expect(removed.status).toBe(204);
      const [restored] = await getDays(1, 1);
      expect(restored.members[0].id).toBe(skipped);
      expect(restored.events).toEqual([]);
    });

    it("変えられる日の人には、スキップしたときのその日の日直が返されること", async () => {
      const [first] = await getDays(1, 1);

      // 2人なので、スキップするともう1人が務める
      expect(first.members[0].if_skipped?.id).not.toBe(first.members[0].id);
      expect(first.members[0].if_skipped).toBeTruthy();
    });

    const changes = () =>
      [
        ["skips", { date: day(1), member: "student_1" }],
        [
          "swaps",
          {
            date: day(1),
            member: "student_1",
            partner: { date: day(2), member: "student_2" },
          },
        ],
        ["additions", { date: day(1) }],
      ] as const;

    it("認証なしでは、どの変更も取り消しも401が返されること", async () => {
      const responses = await Promise.all([
        ...changes().map(([change, body]) => post(change, body)),
        remove("any"),
      ]);

      expect(responses.map((r) => r.status)).toEqual([401, 401, 401, 401]);
    });

    it("グループを変える権限が無いロールでは、どの変更も取り消しも403が返され、日直が変わらないこと", async () => {
      const display = await auth.createUser({
        uid: `test_display_${Date.now()}`,
      });
      onTestFinished(() => auth.deleteUser(display.uid));
      const { idToken } = await login(display);
      await grantGroup(display.uid, "test_group_1", "roles/group.display");
      const before = await getDays(1, 2);

      const responses = await Promise.all([
        ...changes().map(([change, body]) => post(change, body, idToken)),
        remove("any", idToken),
      ]);

      expect(responses.map((r) => r.status)).toEqual([403, 403, 403, 403]);
      expect(await getDays(1, 2)).toEqual(before);
    });

    it("参加していないグループの日直は、どの変更も取り消しも404が返されること", async () => {
      const outsider = await auth.createUser({
        uid: `test_outsider_${Date.now()}`,
      });
      onTestFinished(() => auth.deleteUser(outsider.uid));
      const { idToken } = await login(outsider);

      const responses = await Promise.all([
        ...changes().map(([change, body]) => post(change, body, idToken)),
        remove("any", idToken),
      ]);

      expect(responses.map((r) => r.status)).toEqual([404, 404, 404, 404]);
    });

    it("その日の日直でない人を飛ばそうとすると409が返されること", async () => {
      const [first] = await getDays(1, 1);
      const other =
        first.members[0].id === "student_1" ? "student_2" : "student_1";

      const response = await post(
        "skips",
        { date: day(1), member: other },
        loginResult.idToken,
      );

      expect(response.status).toBe(409);
    });

    it("日直のない日に日直を置くと201が返され、その日に日直が付き、取り消せること", async () => {
      const rule = await firestore
        .collection("groups/test_group_1/dayduty_rules")
        .add({ enabled: true, start: { date: day(1) }, end: { date: day(2) } });
      onTestFinished(async () => {
        await rule.delete();
      });
      const [before] = await getDays(1, 1);
      expect(before.members).toEqual([]);

      const response = await post(
        "additions",
        { date: day(1) },
        loginResult.idToken,
      );

      expect(response.status).toBe(201);
      const { id } = (await response.json()) as { id: string };
      const [after] = await getDays(1, 1);
      expect(after.members).toHaveLength(1);

      const again = await post(
        "additions",
        { date: day(1) },
        loginResult.idToken,
      );
      expect(again.status).toBe(409);

      expect((await remove(id, loginResult.idToken)).status).toBe(204);
      const [restored] = await getDays(1, 1);
      expect(restored.members).toEqual([]);
    });

    it("スキップする生徒がないと400が返されること", async () => {
      const response = await post(
        "skips",
        { date: day(1) },
        loginResult.idToken,
      );

      expect(response.status).toBe(400);
    });

    it("今日より前の日を飛ばそうとすると400が返されること", async () => {
      const response = await post(
        "skips",
        { date: day(-1), member: "student_1" },
        loginResult.idToken,
      );

      expect(response.status).toBe(400);
    });

    it("スキップした番が過ぎた日にもう来ている変更を取り消そうとすると400が返されること", async () => {
      // 昨日 student_1 の 0 回目の番が来て、スキップした
      await firestore
        .doc(`groups/test_group_1/dayduty_days/${day(-1)}`)
        .set({ date: day(-1), members: [], turns: { student_1: 1 } });
      await firestore
        .doc("groups/test_group_1/dayduty_members/student_1")
        .set({ turns: 1 });
      const ref = await firestore
        .collection("groups/test_group_1/dayduty_records")
        .add({
          created_by: "test_user_1",
          created_at: new Date(),
          ops: [{ date: day(-1), kind: "skip", member: "student_1", turn: 0 }],
        });

      const response = await remove(ref.id, loginResult.idToken);

      expect(response.status).toBe(400);
    });

    it("後から別の変更を加えていても、先の変更を取り消せること", async () => {
      const [first] = await getDays(1, 1);
      const created = await post(
        "skips",
        { date: day(1), member: first.members[0].id },
        loginResult.idToken,
      );
      const { id } = (await created.json()) as { id: string };
      const [second] = await getDays(2, 2);
      await post(
        "skips",
        { date: day(2), member: second.members[0].id },
        loginResult.idToken,
      );

      const response = await remove(id, loginResult.idToken);

      expect(response.status).toBe(204);
    });

    it("入れ替えると201が返され、2つの日の日直が入れ替わること", async () => {
      const [first, second] = await getDays(1, 2);

      const response = await post(
        "swaps",
        {
          date: day(1),
          member: first.members[0].id,
          partner: { date: day(2), member: second.members[0].id },
        },
        loginResult.idToken,
      );

      expect(response.status).toBe(201);
      const after = await getDays(1, 2);
      expect(after.map((d) => d.members[0].id)).toEqual([
        second.members[0].id,
        first.members[0].id,
      ]);
    });

    it("入れ替えられないとき、日直が変わっていれば409、日直をしない日に当たれば422が返されること", async () => {
      const [first, second] = await getDays(1, 2);
      const swap = (member: string, partner: string) =>
        post(
          "swaps",
          {
            date: day(1),
            member,
            partner: { date: day(2), member: partner },
          },
          loginResult.idToken,
        );
      const [a, b] = [first.members[0].id, second.members[0].id];

      // どちらの日も、その日の日直でない人
      expect((await swap(b, a)).status).toBe(409);

      // 2日目の人は、1日目に日直をしない
      const rule = await firestore
        .collection("groups/test_group_1/dayduty_rules")
        .add({
          enabled: true,
          member: b,
          start: { date: day(1) },
          end: { date: day(2) },
        });
      const blocked = await swap(a, b);
      await rule.delete();

      expect(blocked.status).toBe(422);
    });

    it("同じ人どうしを入れ替えようとすると400が返されること", async () => {
      const [first, , third] = await getDays(1, 3);
      expect(third.members[0].id).toBe(first.members[0].id);

      const response = await post(
        "swaps",
        {
          date: day(1),
          member: first.members[0].id,
          partner: { date: day(3), member: third.members[0].id },
        },
        loginResult.idToken,
      );

      expect(response.status).toBe(400);
    });

    it("入れ替える相手がないと400が返されること", async () => {
      const response = await post(
        "swaps",
        { date: day(1), member: "student_1" },
        loginResult.idToken,
      );

      expect(response.status).toBe(400);
    });

    it("ない変更を取り消そうとすると404が返されること", async () => {
      const response = await remove("missing", loginResult.idToken);

      expect(response.status).toBe(404);
    });
  });

  describe("生徒ごとの除外日", () => {
    const day = (days: number) =>
      DateTime.now().setZone("Asia/Tokyo").plus({ days }).toISODate();
    const rules = "/api/v1/groups/test_group_1/dayduty/rules";
    const send = (
      method: string,
      path: string,
      body?: unknown,
      idToken = loginResult.idToken,
    ) =>
      app.request(path, {
        method,
        headers: {
          "Content-Type": "application/json",
          ...(idToken ? { Authorization: `Bearer ${idToken}` } : {}),
        },
        ...(body === undefined ? {} : { body: JSON.stringify(body) }),
      });
    const list = async () =>
      (
        (await (await send("GET", rules)).json()) as {
          items: { id: string; member?: { id: string } }[];
        }
      ).items;
    const everyWednesday = {
      member: "student_1",
      recurrence: "RRULE:FREQ=WEEKLY;BYDAY=WE",
    };

    beforeEach(async () => {
      await firestore.collection("classmates").doc("student_2").set({
        group_id: "test_group_1",
        role: "student",
        stuNo: 2,
        name: "Second Student",
      });
      return async () => {
        const docs = await firestore
          .collection("groups/test_group_1/dayduty_rules")
          .get();
        await Promise.all(docs.docs.map((doc) => doc.ref.delete()));
      };
    });

    it("加えた除外日が一覧に出て、置き換えと削除ができること", async () => {
      const created = await send("POST", rules, everyWednesday);

      expect(created.status).toBe(201);
      const rule = (await created.json()) as { id: string };
      expect(rule).toEqual({
        id: expect.any(String),
        member: { id: "student_1", name: "Test Student" },
        recurrence: "RRULE:FREQ=WEEKLY;BYDAY=WE",
        enabled: true,
      });
      expect(await list()).toEqual([rule]);

      const replacement = {
        member: "student_2",
        start: { date: "2026-12-21" },
        end: { date: "2026-12-26" },
      };
      const replaced = await send("PUT", `${rules}/${rule.id}`, replacement);

      expect(replaced.status).toBe(200);
      expect(await replaced.json()).toEqual({
        ...replacement,
        id: rule.id,
        member: { id: "student_2", name: "Second Student" },
        enabled: true,
      });
      expect(await list()).toEqual([
        expect.objectContaining({ id: rule.id, start: replacement.start }),
      ]);

      const removed = await send("DELETE", `${rules}/${rule.id}`);

      expect(removed.status).toBe(204);
      expect(await list()).toEqual([]);
    });

    it("除外日の生徒は、当てはまる日の日直に選ばれないこと", async () => {
      await send("POST", rules, {
        member: "student_1",
        start: { date: day(1) },
        end: { date: day(8) },
      });

      const response = await send(
        "GET",
        `/api/v1/groups/test_group_1/dayduty/days?from=${day(1)}&to=${day(7)}`,
      );
      const { days } = (await response.json()) as {
        days: { members: { id: string }[] }[];
      };

      expect(
        days.flatMap(({ members }) => members.map(({ id }) => id)),
      ).toEqual(Array(7).fill("student_2"));
    });

    it("日直のない日は生徒を指さずに加え、当てはまる日は日直がいないこと", async () => {
      const created = await send("POST", rules, {
        summary: "冬休み",
        start: { date: day(1) },
        end: { date: day(3) },
      });

      expect(created.status).toBe(201);
      expect(await created.json()).toEqual({
        id: expect.any(String),
        summary: "冬休み",
        start: { date: day(1) },
        end: { date: day(3) },
        enabled: true,
      });
      const response = await send(
        "GET",
        `/api/v1/groups/test_group_1/dayduty/days?from=${day(0)}&to=${day(3)}`,
      );
      const { days } = (await response.json()) as {
        days: { members: { id: string }[] }[];
      };
      const [today, ...rest] = days.map(({ members }) =>
        members.map(({ id }) => id),
      );
      // 日直のない日は誰の番も使わないので、明けた日は今日の次の人 (2人なので、もう1人)
      expect(rest.slice(0, 2)).toEqual([[], []]);
      expect(rest[2]).toHaveLength(1);
      expect(rest[2]).not.toEqual(today);
    });

    it("無効にした決まりは当てはまる日にも効かず、有効に戻すとまた効くこと", async () => {
      const created = await send("POST", rules, {
        start: { date: day(1) },
        end: { date: day(3) },
      });
      const { id } = (await created.json()) as { id: string };
      const dutyCounts = async () => {
        const response = await send(
          "GET",
          `/api/v1/groups/test_group_1/dayduty/days?from=${day(1)}&to=${day(3)}`,
        );
        const { days } = (await response.json()) as {
          days: { members: unknown[] }[];
        };
        return days.map(({ members }) => members.length);
      };

      const off = await send("PATCH", `${rules}/${id}`, { enabled: false });

      expect(off.status).toBe(200);
      expect(await off.json()).toEqual({
        id,
        start: { date: day(1) },
        end: { date: day(3) },
        enabled: false,
      });
      expect(await list()).toEqual([
        expect.objectContaining({ id, enabled: false }),
      ]);
      expect(await dutyCounts()).toEqual([1, 1, 1]);

      const on = await send("PATCH", `${rules}/${id}`, { enabled: true });

      expect(await on.json()).toEqual(
        expect.objectContaining({ id, enabled: true }),
      );
      expect(await dutyCounts()).toEqual([0, 0, 1]);
    });

    it("無効な決まりは、中身を置き換えても無効なままなこと", async () => {
      const created = await send("POST", rules, everyWednesday);
      const { id } = (await created.json()) as { id: string };
      await send("PATCH", `${rules}/${id}`, { enabled: false });

      const replaced = await send("PUT", `${rules}/${id}`, {
        member: "student_1",
        recurrence: "RRULE:FREQ=WEEKLY;BYDAY=FR",
      });

      expect(await replaced.json()).toEqual(
        expect.objectContaining({
          recurrence: "RRULE:FREQ=WEEKLY;BYDAY=FR",
          enabled: false,
        }),
      );
      expect(await list()).toEqual([
        expect.objectContaining({ id, enabled: false }),
      ]);
    });

    it("日直のない日は、生徒ごとの除外日より先に並ぶこと", async () => {
      await send("POST", rules, everyWednesday);
      await send("POST", rules, {
        recurrence: "RRULE:FREQ=WEEKLY;BYDAY=SA,SU",
      });

      expect((await list()).map(({ member }) => member?.id)).toEqual([
        undefined,
        "student_1",
      ]);
    });

    it("出席番号の順に並び、抜けた生徒の除外日は出ないこと", async () => {
      await firestore.collection("classmates").doc("student_3").set({
        group_id: "test_group_1",
        role: "student",
        stuNo: 3,
        name: "Third Student",
      });
      for (const member of ["student_3", "student_2", "student_1"]) {
        const created = await send("POST", rules, {
          ...everyWednesday,
          member,
        });
        expect(created.status).toBe(201);
      }
      await firestore.collection("classmates").doc("student_3").set({
        group_id: "test_group_1",
        role: "student",
        left_date: "2026-01-01",
      });

      expect((await list()).map(({ member }) => member?.id)).toEqual([
        "student_1",
        "student_2",
      ]);
    });

    it.each([
      [
        "毎週の曜日を、終わりの日まで",
        "RRULE:FREQ=WEEKLY;BYDAY=WE,FR;UNTIL=20270317",
      ],
      ["毎月の最後の金曜日", "RRULE:FREQ=MONTHLY;BYDAY=-1FR"],
      [
        "毎月の第3水曜日を、終わりの日まで",
        "RRULE:FREQ=MONTHLY;BYDAY=3WE;UNTIL=20270317",
      ],
    ])("画面が作る繰り返し (%s) を受け付けること", async (_, recurrence) => {
      const created = await send("POST", rules, {
        member: "student_1",
        recurrence,
      });

      expect(created.status).toBe(201);
    });

    it("繰り返しの始まりを最初の回にすれば受け付けること", async () => {
      const created = await send("POST", rules, {
        member: "student_1",
        start: { date: "2026-12-16" },
        end: { date: "2026-12-17" },
        recurrence: "RRULE:FREQ=MONTHLY;BYDAY=3WE;UNTIL=20270317",
      });

      expect(created.status).toBe(201);
    });

    it.each([
      ["日付も繰り返しもない", { member: "student_1" }],
      [
        "繰り返さないのに終わりがない",
        { member: "student_1", start: { date: "2026-12-21" } },
      ],
      [
        "終わりが始まりより前",
        {
          member: "student_1",
          start: { date: "2026-12-21" },
          end: { date: "2026-12-21" },
        },
      ],
      [
        "時刻の単位の繰り返し",
        { member: "student_1", recurrence: "RRULE:FREQ=HOURLY" },
      ],
      [
        "始まりが繰り返しの最初の回でない",
        {
          ...everyWednesday,
          start: { date: "2026-12-21" },
          end: { date: "2026-12-22" },
        },
      ],
      ["グループにいない生徒", { ...everyWednesday, member: "student_x" }],
      ["名前が51文字", { ...everyWednesday, summary: "あ".repeat(51) }],
    ])("%sと400が返されること", async (_, body) => {
      const created = await send("POST", rules, body);

      expect(created.status).toBe(400);
      expect(await list()).toEqual([]);
    });

    it("抜けた生徒には加えられないこと", async () => {
      await firestore.collection("classmates").doc("student_2").set({
        group_id: "test_group_1",
        role: "student",
        left_date: "2026-01-01",
      });

      const created = await send("POST", rules, {
        ...everyWednesday,
        member: "student_2",
      });

      expect(created.status).toBe(400);
    });

    it("ない除外日を置き換え・切り替え・削除しようとすると404が返されること", async () => {
      const [replaced, patched, removed] = await Promise.all([
        send("PUT", `${rules}/missing`, everyWednesday),
        send("PATCH", `${rules}/missing`, { enabled: false }),
        send("DELETE", `${rules}/missing`),
      ]);

      expect(replaced.status).toBe(404);
      expect(patched.status).toBe(404);
      expect(removed.status).toBe(404);
    });

    it("グループが存在しないと404が返されること", async () => {
      await firestore.collection("groups").doc("test_group_1").delete();

      const [listed, created] = await Promise.all([
        send("GET", rules),
        send("POST", rules, everyWednesday),
      ]);

      expect(listed.status).toBe(404);
      expect(created.status).toBe(404);
    });

    it("認証なしでは401が返されること", async () => {
      const response = await send("GET", rules, undefined, "");

      expect(response.status).toBe(401);
    });

    it("グループを変える権限が無いロールでは、見られても変えられないこと", async () => {
      const display = await auth.createUser({
        uid: `test_display_${Date.now()}`,
      });
      onTestFinished(() => auth.deleteUser(display.uid));
      const { idToken } = await login(display);
      await grantGroup(display.uid, "test_group_1", "roles/group.display");

      const [listed, created, replaced, patched, removed] = await Promise.all([
        send("GET", rules, undefined, idToken),
        send("POST", rules, everyWednesday, idToken),
        send("PUT", `${rules}/any`, everyWednesday, idToken),
        send("PATCH", `${rules}/any`, { enabled: false }, idToken),
        send("DELETE", `${rules}/any`, undefined, idToken),
      ]);

      expect(listed.status).toBe(200);
      expect(created.status).toBe(403);
      expect(replaced.status).toBe(403);
      expect(patched.status).toBe(403);
      expect(removed.status).toBe(403);
    });
  });
});
