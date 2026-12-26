import type { UserRecord } from "firebase-admin/auth";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { clearBindings, grantGroup } from "../../../tests/helpers/bindings.js";
import type { LoginResult } from "../../../tests/helpers/users.js";
import { login } from "../../../tests/helpers/users.js";
import { weatherPoint } from "../../../tests/helpers/weather_point.js";
import { auth, firestore } from "../../clients/firebase.js";
import { app } from "../../routes.js";
import { fetchGoogleCalendarEvents } from "../../services/google_calendar_service.js";

afterEach(clearBindings);

vi.mock("../../services/google_calendar_service.js", () => ({
  fetchGoogleCalendarEvents: vi.fn(),
}));

const mockFetchGoogleCalendarEvents = vi.mocked(fetchGoogleCalendarEvents);

describe("Events Controller", () => {
  let user: UserRecord;
  let loginResult: LoginResult;

  beforeEach(async () => {
    mockFetchGoogleCalendarEvents.mockResolvedValue({ items: [] });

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

    it("カレンダーIDが設定されていない場合は500が返されること", async () => {
      await firestore.collection("groups").doc("test_group_2").set({
        name: "Test Group without Calendar",
        classes_calendar_id: "",
        events_calendar_id: "",
        slack_event_channel_id: "",
        weather_point: weatherPoint,
      });

      await grantGroup(user.uid, "test_group_2");

      const response = await app.request(
        "/api/v1/groups/test_group_2/events?from=2024-01-01T00:00:00%2B09:00&limit=10",
        {
          method: "GET",
          headers: {
            Authorization: `Bearer ${loginResult.idToken}`,
          },
        },
      );

      expect(response.status).toBe(500);

      await firestore.collection("groups").doc("test_group_2").delete();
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

    it("正常にイベント一覧を取得できること", async () => {
      const response = await app.request(
        "/api/v1/groups/test_group_1/events?from=2024-01-01T00:00:00%2B09:00&limit=10",
        {
          method: "GET",
          headers: {
            Authorization: `Bearer ${loginResult.idToken}`,
          },
        },
      );

      expect(response.status).toBe(200);
      const json = await response.json();
      expect(json).toHaveProperty("items");
      expect(Array.isArray(json.items)).toBe(true);
    });

    it.each([
      {
        start: "2024-01-01T10:00:00+05:30",
        end: "2024-01-01T11:30:00+09:00",
      },
      { start: "2024-01-01T01:00:00Z", end: "2024-01-01T02:30:00Z" },
    ])(
      "時刻のあるイベントは、Google の日時 ($start) を書き換えずに返すこと",
      async ({ start, end }) => {
        mockFetchGoogleCalendarEvents.mockResolvedValueOnce({
          items: [
            {
              id: "meeting",
              summary: "説明会",
              start: { dateTime: start },
              end: { dateTime: end },
            },
          ],
        });

        const response = await app.request(
          "/api/v1/groups/test_group_1/events?from=2024-01-01T00:00:00%2B09:00&limit=10",
          {
            method: "GET",
            headers: {
              Authorization: `Bearer ${loginResult.idToken}`,
            },
          },
        );

        expect(response.status).toBe(200);
        expect(await response.json()).toEqual({
          items: [
            {
              id: "meeting",
              startAt: start,
              endAt: end,
              start: { dateTime: start },
              end: { dateTime: end },
              title: "説明会",
              isAllDay: false,
            },
          ],
        });
      },
    );

    it("日時のないイベントがあっても、ほかのイベントを返すこと", async () => {
      mockFetchGoogleCalendarEvents.mockResolvedValueOnce({
        items: [
          { id: "no-date", summary: "日時なし" },
          {
            id: "festival",
            summary: "文化祭",
            start: { date: "2024-01-01" },
            end: { date: "2024-01-02" },
          },
        ],
      });

      const response = await app.request(
        "/api/v1/groups/test_group_1/events?from=2024-01-01T00:00:00%2B09:00&limit=10",
        {
          method: "GET",
          headers: {
            Authorization: `Bearer ${loginResult.idToken}`,
          },
        },
      );

      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({
        items: [
          {
            id: "festival",
            startAt: "2024-01-01",
            endAt: "2024-01-02",
            start: { date: "2024-01-01" },
            end: { date: "2024-01-02" },
            title: "文化祭",
            isAllDay: true,
          },
        ],
      });
    });

    it("toパラメータありで正常にイベント一覧を取得できること", async () => {
      const response = await app.request(
        "/api/v1/groups/test_group_1/events?from=2024-01-01T00:00:00%2B09:00&to=2024-01-02T00:00:00%2B09:00&limit=10",
        {
          method: "GET",
          headers: {
            Authorization: `Bearer ${loginResult.idToken}`,
          },
        },
      );

      expect(response.status).toBe(200);
      const json = await response.json();
      expect(json).toHaveProperty("items");
      expect(Array.isArray(json.items)).toBe(true);
    });
  });

  describe("イベントの追加・変更・削除", () => {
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
