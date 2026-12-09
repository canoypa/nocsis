import type { UserRecord } from "firebase-admin/auth";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { clearBindings, grantGroup } from "../../../tests/helpers/bindings.js";
import { type LoginResult, login } from "../../../tests/helpers/users.js";
import { auth, firestore } from "../../clients/firebase.js";
import { app } from "../../routes.js";
import { canReadCalendar } from "../../services/calendar_access_service.js";

// 外部 API の msw はエミュレータと同時に使えないので、カレンダーを読むところを差し替える
vi.mock("../../services/calendar_access_service.js", () => ({
  canReadCalendar: vi.fn(),
}));

const GROUP_ID = "test_group_calendars";
const path = `/api/v1/groups/${GROUP_ID}/calendars`;
const READER_EMAIL = "events-reader@demo-nocsis.iam.gserviceaccount.com";

/** 共有先のサービスアカウントで読めるカレンダー */
const readableCalendars = (...ids: string[]) =>
  vi
    .mocked(canReadCalendar)
    .mockImplementation(async (calendarId) => ids.includes(calendarId));

afterEach(clearBindings);

describe("グループのカレンダー", () => {
  let admin: UserRecord;
  let adminLogin: LoginResult;

  beforeEach(async () => {
    admin = await auth.createUser({ uid: "test_calendars_admin" });
    adminLogin = await login(admin);
    await firestore.doc(`groups/${GROUP_ID}`).set({
      name: "教室",
      classes_calendar_id: "classes-old",
      events_calendar_id: "events-old",
    });
    await grantGroup(admin.uid, GROUP_ID);

    return async () => {
      await auth.deleteUser(admin.uid);
      await firestore.doc(`groups/${GROUP_ID}`).delete();
    };
  });

  const get = (idToken = adminLogin.idToken) =>
    app.request(path, {
      headers: {
        Authorization: `Bearer ${idToken}`,
        Accept: "application/json",
      },
    });

  const put = (kind: string, body: unknown, idToken = adminLogin.idToken) =>
    app.request(`${path}/${kind}`, {
      method: "PUT",
      headers: {
        Authorization: `Bearer ${idToken}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify(body),
    });

  const savedIds = async () => {
    const snapshot = await firestore.doc(`groups/${GROUP_ID}`).get();
    return [
      snapshot.get("classes_calendar_id"),
      snapshot.get("events_calendar_id"),
    ];
  };

  describe("GET", () => {
    it("共有先と、今のカレンダーをそれぞれ読めるかを返す", async () => {
      readableCalendars("classes-old");

      const response = await get();

      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({
        readerEmail: READER_EMAIL,
        classes: { calendarId: "classes-old", readable: true },
        events: { calendarId: "events-old", readable: false },
      });
    });

    it("グループを見るだけの人には 403 を返す", async () => {
      const viewer = await auth.createUser({ uid: "test_calendars_viewer" });
      await grantGroup(viewer.uid, GROUP_ID, "roles/group.viewer");

      const response = await get((await login(viewer)).idToken);

      expect(response.status).toBe(403);
      expect(vi.mocked(canReadCalendar)).not.toHaveBeenCalled();
      await auth.deleteUser(viewer.uid);
    });

    it("グループに入っていない人には、グループがあることを明かさず 404 を返す", async () => {
      const outsider = await auth.createUser({ uid: "test_calendars_out" });

      const response = await get((await login(outsider)).idToken);

      expect(response.status).toBe(404);
      await auth.deleteUser(outsider.uid);
    });
  });

  describe("PUT", () => {
    it("読めれば、その種類のカレンダーだけを保存し、読めることを返す", async () => {
      readableCalendars("events-new");

      const response = await put("events", { calendarId: " events-new " });

      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({
        calendarId: "events-new",
        readable: true,
      });
      expect(await savedIds()).toEqual(["classes-old", "events-new"]);
    });

    it("もう一方のカレンダーが読めなくても、保存できる", async () => {
      readableCalendars("classes-new");

      const response = await put("classes", { calendarId: "classes-new" });

      expect(response.status).toBe(200);
      expect(await savedIds()).toEqual(["classes-new", "events-old"]);
    });

    it("読めなければ保存せず、読めないことを 400 で返す", async () => {
      readableCalendars();

      const response = await put("events", { calendarId: "events-new" });

      expect(response.status).toBe(400);
      expect(await response.json()).toEqual({
        calendarId: "events-new",
        readable: false,
      });
      expect(await savedIds()).toEqual(["classes-old", "events-old"]);
    });

    it("空の ID は、カレンダーを確かめずに 400 を返す", async () => {
      const response = await put("events", { calendarId: " " });

      expect(response.status).toBe(400);
      expect(vi.mocked(canReadCalendar)).not.toHaveBeenCalled();
      expect(await savedIds()).toEqual(["classes-old", "events-old"]);
    });

    it("授業とイベントのほかの種類は、カレンダーを確かめずに 400 を返す", async () => {
      const response = await put("holidays", { calendarId: "events-new" });

      expect(response.status).toBe(400);
      expect(vi.mocked(canReadCalendar)).not.toHaveBeenCalled();
      expect(await savedIds()).toEqual(["classes-old", "events-old"]);
    });

    it("グループを見るだけの人には、種類が違っても 403 を返す", async () => {
      const viewer = await auth.createUser({ uid: "test_calendars_viewer" });
      await grantGroup(viewer.uid, GROUP_ID, "roles/group.viewer");

      const response = await put(
        "holidays",
        { calendarId: "events-new" },
        (await login(viewer)).idToken,
      );

      expect(response.status).toBe(403);
      await auth.deleteUser(viewer.uid);
    });

    it("グループを見るだけの人には、カレンダーを確かめずに 403 を返す", async () => {
      const viewer = await auth.createUser({ uid: "test_calendars_viewer" });
      await grantGroup(viewer.uid, GROUP_ID, "roles/group.viewer");

      const response = await put(
        "events",
        { calendarId: "events-new" },
        (await login(viewer)).idToken,
      );

      expect(response.status).toBe(403);
      expect(vi.mocked(canReadCalendar)).not.toHaveBeenCalled();
      expect(await savedIds()).toEqual(["classes-old", "events-old"]);
      await auth.deleteUser(viewer.uid);
    });

    it("グループが消えていれば、カレンダーを確かめずに 404 を返す", async () => {
      await firestore.doc(`groups/${GROUP_ID}`).delete();

      const response = await put("events", { calendarId: "events-new" });

      expect(response.status).toBe(404);
      expect(vi.mocked(canReadCalendar)).not.toHaveBeenCalled();
    });
  });
});
