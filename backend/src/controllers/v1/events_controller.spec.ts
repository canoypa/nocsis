import type { UserRecord } from "firebase-admin/auth";
import { afterEach, beforeEach, describe, expect, it } from "vitest";

import { clearBindings, grantGroup } from "../../../tests/helpers/bindings.js";
import type { LoginResult } from "../../../tests/helpers/users.js";
import { login } from "../../../tests/helpers/users.js";
import { weatherPoint } from "../../../tests/helpers/weather_point.js";
import { auth, firestore } from "../../clients/firebase.js";
import { app } from "../../routes.js";

afterEach(clearBindings);

describe("Events Controller", () => {
  let user: UserRecord;
  let loginResult: LoginResult;

  beforeEach(async () => {
    user = await auth.createUser({ uid: "test_user_1" });
    loginResult = await login(user);

    await firestore.collection("groups").doc("test_group_1").set({
      name: "Test Group",
      events_calendar_id: "test-calendar-id",
      classes_calendar_id: "",
      slack_event_channel_id: "",
      weather_point: weatherPoint,
    });

    await grantGroup(user.uid, "test_group_1");
  });

  afterEach(async () => {
    await auth.deleteUser(user.uid);
    await firestore.collection("groups").doc("test_group_1").delete();
  });

  describe("GET /:groupId/events", () => {
    it("認証が必要であること", async () => {
      const response = await app.request(
        "/api/v1/groups/test_group_1/events?from=2024-01-01T00:00:00%2B09:00&limit=10",
        {
          method: "GET",
        },
      );

      expect(response.status).toBe(401);
    });

    it("グループが存在しない場合は404が返されること", async () => {
      const response = await app.request(
        "/api/v1/groups/non-existent-group/events?from=2024-01-01T00:00:00%2B09:00&limit=10",
        {
          method: "GET",
          headers: {
            Authorization: `Bearer ${loginResult.idToken}`,
          },
        },
      );

      expect(response.status).toBe(404);
    });

    it("グループに参加していない場合は、グループがあることを明かさず404が返されること", async () => {
      const unauthorizedUser = await auth.createUser({ uid: "test_user_2" });
      const unauthorizedLoginResult = await login(unauthorizedUser);

      const response = await app.request(
        "/api/v1/groups/test_group_1/events?from=2024-01-01T00:00:00%2B09:00&limit=10",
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

    it("不正な日付フォーマットの場合は400が返されること", async () => {
      const response = await app.request(
        "/api/v1/groups/test_group_1/events?from=invalid-date&limit=10",
        {
          method: "GET",
          headers: {
            Authorization: `Bearer ${loginResult.idToken}`,
          },
        },
      );

      expect(response.status).toBe(400);
    });

    it("不正なtoパラメータの場合は400が返されること", async () => {
      const response = await app.request(
        "/api/v1/groups/test_group_1/events?from=2024-01-01T00:00:00%2B09:00&to=invalid-date&limit=10",
        {
          method: "GET",
          headers: {
            Authorization: `Bearer ${loginResult.idToken}`,
          },
        },
      );

      expect(response.status).toBe(400);
    });

    it("不正なlimitの場合は400が返されること", async () => {
      const response = await app.request(
        "/api/v1/groups/test_group_1/events?from=2024-01-01T00:00:00%2B09:00&limit=invalid",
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

  describe("イベントの追加・変更・削除と一覧", () => {
    const events = "/api/v1/groups/test_group_1/events";

    beforeEach(() => grantGroup(user.uid, "test_group_1", "roles/group.admin"));

    afterEach(() =>
      firestore.recursiveDelete(
        firestore.collection("groups/test_group_1/events"),
      ),
    );

    const send = async (
      method: string,
      path: string,
      body?: object,
      idToken = loginResult.idToken,
    ) =>
      app.request(path, {
        method,
        headers: {
          Authorization: `Bearer ${idToken}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify(body),
      });

    const statusOf = async (id: string) =>
      (await send("GET", `${events}/${id}`)).status;

    const meeting = {
      title: "テスト保護者会",
      location: "体育館",
      start: { dateTime: "2027-01-06T10:00:00+09:00" },
      end: { dateTime: "2027-01-06T11:00:00+09:00" },
    };
    const weekly = {
      ...meeting,
      recurrence: "RRULE:FREQ=WEEKLY;BYDAY=WE;UNTIL=20270127",
    };

    const create = async (body: object) => {
      const response = await send("POST", events, body);
      expect(response.status).toBe(201);
      return (await response.json()) as { id: string };
    };

    /** 毎週のイベントを追加し、ほかの回の ID を日付から作れるようにする */
    const createWeekly = async () => {
      const { id } = await create(weekly);
      const [eventId] = id.split("_");
      return (day: string) => `${eventId}_${day}`;
    };

    const list = async (query: Record<string, string>) => {
      const response = await send(
        "GET",
        `${events}?${new URLSearchParams(query)}`,
      );
      expect(response.status).toBe(200);
      const { items } = (await response.json()) as {
        items: { id: string; title: string; startAt: string }[];
      };
      return items;
    };
    const startsIn = async (query: Record<string, string>) =>
      (await list(query)).map(({ startAt }) => startAt);

    it("期間にかかるイベントを、始まりの早い順に返すこと", async () => {
      await create({
        ...meeting,
        title: "午後の会",
        start: { dateTime: "2027-01-06T13:00:00+09:00" },
        end: { dateTime: "2027-01-06T14:00:00+09:00" },
      });
      const { id } = await create(meeting);
      await create({
        title: "冬休み",
        start: { date: "2026-12-25" },
        end: { date: "2027-01-07" },
      });

      const items = await list({
        from: "2027-01-06T00:00:00+09:00",
        to: "2027-01-07T00:00:00+09:00",
      });

      expect(items.map(({ title }) => title)).toEqual([
        "冬休み",
        "テスト保護者会",
        "午後の会",
      ]);
      expect(items[1]).toEqual({
        ...meeting,
        id,
        startAt: "2027-01-06T10:00:00+09:00",
        endAt: "2027-01-06T11:00:00+09:00",
        isAllDay: false,
      });
    });

    it("ちょうど from に終わるイベントと、to に始まるイベントを返さないこと", async () => {
      await create({
        title: "前日",
        start: { date: "2027-01-05" },
        end: { date: "2027-01-06" },
      });
      await create({
        title: "翌日",
        start: { date: "2027-01-07" },
        end: { date: "2027-01-08" },
      });

      expect(
        await list({
          from: "2027-01-06T00:00:00+09:00",
          to: "2027-01-07T00:00:00+09:00",
        }),
      ).toEqual([]);
    });

    it("始まりと終わりが同じイベントを、始まる日にだけ返すこと", async () => {
      const midnight = { dateTime: "2027-01-06T00:00:00+09:00" };
      // API では作れないが、Google カレンダーから取り込むと入る
      await firestore.doc("groups/test_group_1/events/deadline").set({
        title: "締め切り",
        start: midnight,
        end: midnight,
        ends_at: new Date(midnight.dateTime),
      });

      expect(
        await startsIn({
          from: "2027-01-06T00:00:00+09:00",
          to: "2027-01-07T00:00:00+09:00",
        }),
      ).toEqual([midnight.dateTime]);
      expect(
        await startsIn({
          from: "2027-01-05T00:00:00+09:00",
          to: "2027-01-06T00:00:00+09:00",
        }),
      ).toEqual([]);
    });

    it("保存の形に合わないイベントがあっても、ほかのイベントを返すこと", async () => {
      await create(meeting);
      await firestore.doc("groups/test_group_1/events/broken").set({
        title: "",
        ends_at: new Date("2027-02-01T00:00:00+09:00"),
      });

      const items = await list({ from: "2027-01-01T00:00:00+09:00" });

      expect(items.map(({ title }) => title)).toEqual(["テスト保護者会"]);
    });

    it("繰り返すイベントを1回ずつに分け、変えた回と取りやめた回を当てて返すこと", async () => {
      const idOf = await createWeekly();
      await send("PUT", `${events}/${idOf("20270113")}`, {
        ...meeting,
        title: "延期した会",
        start: { dateTime: "2027-01-14T10:00:00+09:00" },
        end: { dateTime: "2027-01-14T11:00:00+09:00" },
      });
      await send("DELETE", `${events}/${idOf("20270120")}`);

      const items = await list({
        from: "2027-01-07T00:00:00+09:00",
        to: "2027-02-28T00:00:00+09:00",
      });

      expect(
        items.map(({ id, title, startAt }) => [id, title, startAt]),
      ).toEqual([
        [idOf("20270113"), "延期した会", "2027-01-14T10:00:00+09:00"],
        [idOf("20270127"), "テスト保護者会", "2027-01-27T10:00:00+09:00"],
      ]);
    });

    it("期間の外から中へ動かした回を返し、中から外へ動かした回を返さないこと", async () => {
      const idOf = await createWeekly();
      const moveTo = (day: string) => ({
        ...meeting,
        start: { dateTime: `${day}T10:00:00+09:00` },
        end: { dateTime: `${day}T11:00:00+09:00` },
      });
      await send("PUT", `${events}/${idOf("20270106")}`, moveTo("2027-01-21"));
      await send("PUT", `${events}/${idOf("20270120")}`, moveTo("2027-01-29"));

      expect(
        await startsIn({
          from: "2027-01-18T00:00:00+09:00",
          to: "2027-01-25T00:00:00+09:00",
        }),
      ).toEqual(["2027-01-21T10:00:00+09:00"]);
    });

    it("前の日から続いている回も返すこと", async () => {
      await create({
        title: "毎週の合宿",
        start: { date: "2027-01-08" },
        end: { date: "2027-01-11" },
        recurrence: "RRULE:FREQ=WEEKLY;BYDAY=FR",
      });

      expect(
        await startsIn({
          from: "2027-01-17T12:00:00+09:00",
          to: "2027-01-18T00:00:00+09:00",
        }),
      ).toEqual(["2027-01-15"]);
    });

    it("to を省くと、終わりのない繰り返しでも limit 件まで返すこと", async () => {
      await create({
        title: "閏日の会",
        start: { date: "2028-02-29" },
        end: { date: "2028-03-01" },
        recurrence: "RRULE:FREQ=YEARLY;BYMONTH=2;BYMONTHDAY=29",
      });

      expect(
        await startsIn({ from: "2027-01-01T00:00:00+09:00", limit: "3" }),
      ).toEqual(["2028-02-29", "2032-02-29", "2036-02-29"]);
    });

    it.each([
      { from: "0001-01-01T00:00:00Z", to: "9999-12-31T00:00:00Z", count: 250 },
      { from: "2100-06-01T00:00:00Z", to: "9999-12-31T00:00:00Z", count: 0 },
      { from: "2027-01-10T00:00:00Z", to: "2027-01-05T00:00:00Z", count: 0 },
    ])(
      "極端な期間 ($from から $to) でも、$count 件を返すこと",
      async ({ from, to, count }) => {
        await create({ ...meeting, recurrence: "RRULE:FREQ=DAILY" });

        expect(await list({ from, to })).toHaveLength(count);
      },
    );

    it("大きすぎる limit は、2500件までにして返すこと", async () => {
      await create({ ...meeting, recurrence: "RRULE:FREQ=DAILY" });

      expect(
        await list({ from: "2027-01-01T00:00:00+09:00", limit: "100000" }),
      ).toHaveLength(2500);
    });

    it("limit に届くまで何十年も先を調べる繰り返しも返すこと", async () => {
      await create({
        title: "毎月の会",
        start: { date: "2027-01-29" },
        end: { date: "2027-01-30" },
        recurrence: "RRULE:FREQ=DAILY;BYMONTHDAY=29",
      });

      const starts = await startsIn({
        from: "2027-01-01T00:00:00+09:00",
        limit: "2500",
      });

      // 2027 年から 2099 年までの 876 か月から、29日のない2月を除いた数
      expect(starts).toHaveLength(876 - 55);
      expect(new Set(starts).size).toBe(starts.length);
    });

    it("Google カレンダーの ID が無いグループでも、一覧を返すこと", async () => {
      await firestore
        .doc("groups/test_group_1")
        .update({ events_calendar_id: "" });

      expect(await list({ from: "2027-01-01T00:00:00+09:00" })).toEqual([]);
    });

    it("時刻のあるイベントを追加し、日本時間にそろえて返すこと", async () => {
      const created = await create({
        ...meeting,
        start: { dateTime: "2027-01-06T01:00:00Z" },
      });

      expect(created).toEqual({
        ...meeting,
        id: expect.any(String),
        startAt: "2027-01-06T10:00:00+09:00",
        endAt: "2027-01-06T11:00:00+09:00",
        isAllDay: false,
      });
      const response = await send("GET", `${events}/${created.id}`);
      expect(await response.json()).toEqual(created);
    });

    it("終日のイベントに置き換え、本文に無い項目を外すこと", async () => {
      const { id } = await create(meeting);

      const response = await send("PUT", `${events}/${id}`, {
        title: "テスト文化祭",
        start: { date: "2027-01-09" },
        end: { date: "2027-01-11" },
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({
        id,
        title: "テスト文化祭",
        start: { date: "2027-01-09" },
        end: { date: "2027-01-11" },
        startAt: "2027-01-09",
        endAt: "2027-01-11",
        isAllDay: true,
      });
    });

    it("繰り返しに当たらない日から始めると、その後の最初の回から始まること", async () => {
      const created = await create({
        ...weekly,
        recurrence: "RRULE:FREQ=WEEKLY;BYDAY=FR",
      });

      expect(created).toEqual(
        expect.objectContaining({
          id: expect.stringMatching(/_20270108$/),
          startAt: "2027-01-08T10:00:00+09:00",
          endAt: "2027-01-08T11:00:00+09:00",
        }),
      );
    });

    it("この回だけを変え、ほかの回を変えないこと", async () => {
      const id = await createWeekly();

      const response = await send("PUT", `${events}/${id("20270113")}`, {
        title: "特別保護者会",
        start: { dateTime: "2027-01-14T10:00:00+09:00" },
        end: { dateTime: "2027-01-14T11:00:00+09:00" },
      });

      const changed = await response.json();
      expect(changed).not.toHaveProperty("location");
      expect(changed).toEqual(
        expect.objectContaining({
          id: id("20270113"),
          title: "特別保護者会",
          startAt: "2027-01-14T10:00:00+09:00",
          recurrence: weekly.recurrence,
        }),
      );
      const [same, other] = await Promise.all(
        ["20270113", "20270120"].map(async (day) =>
          (await send("GET", `${events}/${id(day)}`)).json(),
        ),
      );
      expect(same).toEqual(changed);
      expect(other).toEqual(expect.objectContaining({ title: meeting.title }));
    });

    it("これ以降を変えると、前の回を残し、その回から新しいイベントになること", async () => {
      const id = await createWeekly();

      const response = await send(
        "PUT",
        `${events}/${id("20270120")}?scope=following`,
        {
          ...weekly,
          title: "テスト集会",
          start: { dateTime: "2027-01-20T10:00:00+09:00" },
          end: { dateTime: "2027-01-20T11:00:00+09:00" },
        },
      );

      const changed = (await response.json()) as { id: string };
      expect(changed).toEqual(
        expect.objectContaining({
          title: "テスト集会",
          startAt: "2027-01-20T10:00:00+09:00",
        }),
      );
      expect(changed.id).not.toBe(id("20270120"));
      expect(await statusOf(id("20270113"))).toBe(200);
      expect(await statusOf(id("20270120"))).toBe(404);
      expect(await statusOf(changed.id)).toBe(200);
    });

    it("すべてを変えると、前の回も変わること", async () => {
      const id = await createWeekly();

      const response = await send(
        "PUT",
        `${events}/${id("20270120")}?scope=all`,
        {
          ...weekly,
          title: "テスト集会",
          start: { dateTime: "2027-01-20T13:00:00+09:00" },
          end: { dateTime: "2027-01-20T14:00:00+09:00" },
        },
      );

      expect(await response.json()).toEqual(
        expect.objectContaining({ id: id("20270120") }),
      );
      const first = await send("GET", `${events}/${id("20270106")}`);
      expect(await first.json()).toEqual(
        expect.objectContaining({
          title: "テスト集会",
          startAt: "2027-01-06T13:00:00+09:00",
        }),
      );
    });

    it("すべての繰り返しを外すと、変えた回だけの1回のイベントになること", async () => {
      const id = await createWeekly();

      const response = await send(
        "PUT",
        `${events}/${id("20270106")}?scope=all`,
        meeting,
      );

      const single = (await response.json()) as { id: string };
      expect(single).not.toHaveProperty("recurrence");
      expect(await statusOf(single.id)).toBe(200);
      expect(await statusOf(id("20270113"))).toBe(404);
    });

    it.each([
      ["この回だけ", "", [200, 404, 200]],
      ["これ以降", "?scope=following", [200, 404, 404]],
      ["すべて", "?scope=all", [404, 404, 404]],
    ])("%sを消すと、残りの回だけが残ること", async (_, query, expected) => {
      const id = await createWeekly();

      const response = await send(
        "DELETE",
        `${events}/${id("20270113")}${query}`,
      );

      expect(response.status).toBe(204);
      expect(
        await Promise.all(
          ["20270106", "20270113", "20270120"].map((day) => statusOf(id(day))),
        ),
      ).toEqual(expected);
    });

    it("最後に残った回を消すと、イベントも残らないこと", async () => {
      const { id } = await create({
        ...weekly,
        recurrence: "RRULE:FREQ=WEEKLY;UNTIL=20270106",
      });

      await send("DELETE", `${events}/${id}`);

      const { size } = await firestore
        .collection("groups/test_group_1/events")
        .get();
      expect(size).toBe(0);
    });

    it.each([
      ["名前が無い", { ...meeting, title: "" }],
      ["名前が51文字", { ...meeting, title: "あ".repeat(51) }],
      ["終わりが始まりと同じ", { ...meeting, end: meeting.start }],
      [
        "始まりと終わりの種類が違う",
        { ...meeting, end: { date: "2027-01-07" } },
      ],
      ["回数で終わる", { ...weekly, recurrence: "RRULE:FREQ=DAILY;COUNT=3" }],
      [
        "小文字の回数で終わる",
        { ...weekly, recurrence: "RRULE:FREQ=DAILY;count=3" },
      ],
      [
        "知らない項目のある繰り返し",
        { ...weekly, recurrence: "RRULE:FREQ=DAILY;constructor=1" },
      ],
      [
        "無い月の繰り返し",
        { ...weekly, recurrence: "RRULE:FREQ=YEARLY;BYMONTH=13" },
      ],
      [
        "西暦でない暦の繰り返し",
        { ...weekly, recurrence: "RRULE:FREQ=YEARLY;RSCALE=CHINESE" },
      ],
      [
        "週の中の順番を指定した繰り返し",
        { ...weekly, recurrence: "RRULE:FREQ=WEEKLY;BYDAY=3WE" },
      ],
      [
        "年を打ち間違えた",
        { ...meeting, start: { dateTime: "0207-01-06T10:00:00+09:00" } },
      ],
      ["時間単位の繰り返し", { ...weekly, recurrence: "RRULE:FREQ=HOURLY" }],
      [
        "終わりが日時の繰り返し",
        { ...weekly, recurrence: "RRULE:FREQ=DAILY;UNTIL=20270127T000000Z" },
      ],
      [
        "始まりより前に終わる繰り返し",
        { ...weekly, recurrence: "RRULE:FREQ=DAILY;UNTIL=20270105" },
      ],
      [
        "無い日の繰り返し",
        { ...weekly, recurrence: "RRULE:FREQ=YEARLY;BYMONTH=2;BYMONTHDAY=30" },
      ],
    ])("%sイベントは追加できず400が返されること", async (_, body) => {
      expect((await send("POST", events, body)).status).toBe(400);
    });

    it("1回だけの変更が保存できる大きさを超えると400が返されること", async () => {
      const description = "あ".repeat(8192);
      const id = await createWeekly();
      const [eventId] = id("20270113").split("_");
      await firestore.doc(`groups/test_group_1/events/${eventId}`).update({
        overrides: Array.from({ length: 36 }, () => ({
          ...meeting,
          description,
          date: "2027-01-20",
        })),
      });

      const response = await send("PUT", `${events}/${id("20270113")}`, {
        ...meeting,
        description,
      });

      expect(response.status).toBe(400);
    });

    it("この回だけを変えるときに繰り返しを付けると400が返されること", async () => {
      const id = await createWeekly();

      const response = await send("PUT", `${events}/${id("20270113")}`, weekly);

      expect(response.status).toBe(400);
    });

    it("無いイベントと無い回は404が返されること", async () => {
      const id = await createWeekly();
      const paths = [
        "missing",
        id("20270114"),
        id("20271399"),
        id("99991231"),
        id("").slice(0, -1),
      ];

      const responses = await Promise.all(
        paths.flatMap((path) => [
          send("GET", `${events}/${path}`),
          send("PUT", `${events}/${path}`, meeting),
          send("DELETE", `${events}/${path}`),
        ]),
      );

      expect(new Set(responses.map(({ status }) => status))).toEqual(
        new Set([404]),
      );
    });

    it("グループの管理者でなければ、読めるが書き込めないこと", async () => {
      const { id } = await create(meeting);
      const display = await auth.createUser({ uid: "test_display_1" });
      const { idToken } = await login(display);
      await grantGroup(display.uid, "test_group_1", "roles/group.display");

      const [read, created, replaced, removed] = await Promise.all([
        send("GET", `${events}/${id}`, undefined, idToken),
        send("POST", events, meeting, idToken),
        send("PUT", `${events}/${id}`, meeting, idToken),
        send("DELETE", `${events}/${id}`, undefined, idToken),
      ]);
      await auth.deleteUser(display.uid);

      expect(read.status).toBe(200);
      expect(created.status).toBe(403);
      expect(replaced.status).toBe(403);
      expect(removed.status).toBe(403);
    });
  });
});
