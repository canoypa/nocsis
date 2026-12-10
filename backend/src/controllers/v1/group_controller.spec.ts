import type { UserRecord } from "firebase-admin/auth";
import { afterEach, beforeEach, describe, expect, it } from "vitest";

import { clearBindings, grantGroup } from "../../../tests/helpers/bindings.js";
import { type LoginResult, login } from "../../../tests/helpers/users.js";
import { weatherPoint } from "../../../tests/helpers/weather_point.js";
import { auth, firestore } from "../../clients/firebase.js";
import { app } from "../../routes.js";

afterEach(clearBindings);

describe("GroupController", () => {
  describe("GET /api/v1/groups/:id", async () => {
    let user: UserRecord;
    let loginResult: LoginResult;

    beforeEach(async () => {
      user = await auth.createUser({ uid: "test_user_1" });
      loginResult = await login(user);

      const groupRef = firestore.collection("groups").doc("test_group_1");

      await groupRef.set({
        name: "Test Group",
        classes_calendar_id: "classes_calendar_id",
        events_calendar_id: "events_calendar_id",
        dayduty_start_date: "2000-01-01",
        slack_event_channel_id: "slack_event_channel_id",
        weather_point: weatherPoint,
      });

      await grantGroup("test_user_1", "test_group_1", "roles/group.viewer");

      return async () => {
        await auth.deleteUser("test_user_1");
        await groupRef.delete();
      };
    });

    it("グループ情報を取得できること", async () => {
      const response = await app.request("/api/v1/groups/test_group_1", {
        headers: {
          Authorization: `Bearer ${loginResult.idToken}`,
          Accept: "application/json",
        },
      });
      const body = await response.json();

      expect(response.status).toBe(200);
      expect(body).toEqual({
        id: "test_group_1",
        name: "Test Group",
        classes_calendar_id: "classes_calendar_id",
        events_calendar_id: "events_calendar_id",
        dayduty_start_date: "2000-01-01",
        slack_event_channel_id: "slack_event_channel_id",
        weather_point: weatherPoint,
        dayduty_notification_enabled: true,
        event_notification_enabled: true,
      });
    });

    describe("binding が残ったまま、グループが消えている場合", () => {
      beforeEach(async () => {
        await grantGroup("test_user_1", "deleted_group", "roles/group.viewer");
      });

      it("404エラーになること", async () => {
        const response = await app.request("/api/v1/groups/deleted_group", {
          headers: {
            Authorization: `Bearer ${loginResult.idToken}`,
            Accept: "application/json",
          },
        });

        expect(response.status).toBe(404);
      });
    });

    describe("グループが存在しない場合", async () => {
      it("404エラーになること", async () => {
        const response = await app.request("/api/v1/groups/test_group_2", {
          headers: {
            Authorization: `Bearer ${loginResult.idToken}`,
            Accept: "application/json",
          },
        });

        expect(response.status).toBe(404);
      });
    });

    describe("ユーザーがグループに参加していない場合", () => {
      let user: UserRecord;
      let loginResult: LoginResult;

      beforeEach(async () => {
        user = await auth.createUser({ uid: "test_user_not_in_group_1" });
        loginResult = await login(user);

        return async () => {
          await auth.deleteUser(user.uid);
        };
      });

      it("グループがあることを明かさず、404エラーになること", async () => {
        const response = await app.request("/api/v1/groups/test_group_1", {
          headers: {
            Authorization: `Bearer ${loginResult.idToken}`,
            Accept: "application/json",
          },
        });

        expect(response.status).toBe(404);
      });
    });

    describe("認証情報がない場合", () => {
      it("401エラーになること", async () => {
        const response = await app.request("/api/v1/groups/test_group_1", {
          headers: {
            Accept: "application/json",
          },
        });

        expect(response.status).toBe(401);
      });
    });

    describe("認証情報が不正な場合", () => {
      it("401エラーになること", async () => {
        const response = await app.request("/api/v1/groups/test_group_1", {
          headers: {
            Authorization: "Bearer invalid_token",
            Accept: "application/json",
          },
        });

        expect(response.status).toBe(401);
      });
    });
  });

  describe.todo("POST /api/v1/groups/:id", () => {});

  describe("PATCH /api/v1/groups/:id", () => {
    let user: UserRecord;
    let loginResult: LoginResult;

    beforeEach(async () => {
      user = await auth.createUser({ uid: "test_user_1" });
      loginResult = await login(user);

      const groupRef = firestore.collection("groups").doc("test_group_1");

      await groupRef.set({
        name: "Test Group",
        classes_calendar_id: "classes_calendar_id",
        events_calendar_id: "events_calendar_id",
        dayduty_start_date: "2000-01-01",
        slack_event_channel_id: "slack_event_channel_id",
        weather_point: weatherPoint,
      });

      await grantGroup("test_user_1", "test_group_1", "roles/group.admin");

      return async () => {
        await auth.deleteUser("test_user_1");
        await groupRef.delete();
      };
    });

    it("更新できること", async () => {
      const response = await app.request("/api/v1/groups/test_group_1", {
        method: "PATCH",
        headers: {
          Authorization: `Bearer ${loginResult.idToken}`,
          "Content-Type": "application/json",
          Accept: "application/json",
        },
        body: JSON.stringify({
          name: "Updated Test Name",
          slack_event_channel_id: "updated_slack_event_channel_id",
          weather_municipality_code: "131121",
        }),
      });
      const body = await response.json();

      expect(response.status).toBe(200);
      expect(body).toEqual({
        id: "test_group_1",
        name: "Updated Test Name",
        classes_calendar_id: "classes_calendar_id",
        events_calendar_id: "events_calendar_id",
        dayduty_start_date: "2000-01-01",
        slack_event_channel_id: "updated_slack_event_channel_id",
        weather_point: {
          lat: 35.642166,
          lon: 139.638761,
          municipality: {
            code: "131121",
            prefecture: "東京都",
            name: "世田谷区",
          },
        },
        dayduty_notification_enabled: true,
        event_notification_enabled: true,
      });
    });

    describe("天気の地点を変える場合", () => {
      const patch = (body: unknown) =>
        app.request("/api/v1/groups/test_group_1", {
          method: "PATCH",
          headers: {
            Authorization: `Bearer ${loginResult.idToken}`,
            "Content-Type": "application/json",
            Accept: "application/json",
          },
          body: JSON.stringify(body),
        });

      it("市区町村のコードから、その市区町村の点を地点にすること", async () => {
        const response = await patch({ weather_municipality_code: "342084" });

        expect(response.status).toBe(200);
        const snapshot = await firestore
          .collection("groups")
          .doc("test_group_1")
          .get();
        expect(snapshot.get("weather_point")).toEqual({
          lat: 34.582532,
          lon: 133.22262,
          municipality: {
            code: "342084",
            prefecture: "広島県",
            name: "府中市",
          },
        });
      });

      it("一覧にないコードなら400エラーになり、地点を変えないこと", async () => {
        const response = await patch({ weather_municipality_code: "999999" });

        expect(response.status).toBe(400);
        const snapshot = await firestore
          .collection("groups")
          .doc("test_group_1")
          .get();
        expect(snapshot.get("weather_point")).toEqual(weatherPoint);
      });

      it("緯度経度を直に送っても、地点を変えないこと", async () => {
        const response = await patch({
          name: "Updated Test Name",
          weather_point: { lat: 99, lon: 99 },
        });

        expect(response.status).toBe(200);
        const snapshot = await firestore
          .collection("groups")
          .doc("test_group_1")
          .get();
        expect(snapshot.get("weather_point")).toEqual(weatherPoint);
      });
    });

    it("日直開始日を送っても、変えないこと", async () => {
      const response = await app.request("/api/v1/groups/test_group_1", {
        method: "PATCH",
        headers: {
          Authorization: `Bearer ${loginResult.idToken}`,
          "Content-Type": "application/json",
          Accept: "application/json",
        },
        body: JSON.stringify({
          name: "Updated Test Name",
          dayduty_start_date: "2099-12-31",
        }),
      });

      expect(response.status).toBe(200);
      const snapshot = await firestore
        .collection("groups")
        .doc("test_group_1")
        .get();
      expect(snapshot.get("dayduty_start_date")).toBe("2000-01-01");
    });

    describe("一部のデータを更新する場合", () => {
      it("更新できること", async () => {
        const response = await app.request("/api/v1/groups/test_group_1", {
          method: "PATCH",
          headers: {
            Authorization: `Bearer ${loginResult.idToken}`,
            "Content-Type": "application/json",
            Accept: "application/json",
          },
          body: JSON.stringify({
            name: "Updated Test Name",
          }),
        });
        const body = await response.json();

        expect(response.status).toBe(200);
        expect(body).toEqual({
          id: "test_group_1",
          name: "Updated Test Name",
          classes_calendar_id: "classes_calendar_id",
          events_calendar_id: "events_calendar_id",
          dayduty_start_date: "2000-01-01",
          slack_event_channel_id: "slack_event_channel_id",
          weather_point: weatherPoint,
          dayduty_notification_enabled: true,
          event_notification_enabled: true,
        });
      });
    });

    it("通知を受けるかを変えられること", async () => {
      const response = await app.request("/api/v1/groups/test_group_1", {
        method: "PATCH",
        headers: {
          Authorization: `Bearer ${loginResult.idToken}`,
          "Content-Type": "application/json",
          Accept: "application/json",
        },
        body: JSON.stringify({
          dayduty_notification_enabled: false,
          event_notification_enabled: false,
        }),
      });
      const body = await response.json();

      expect(response.status).toBe(200);
      expect(body).toMatchObject({
        dayduty_notification_enabled: false,
        event_notification_enabled: false,
      });
    });

    it("通知の項目を送らなければ、書き込まないこと", async () => {
      await app.request("/api/v1/groups/test_group_1", {
        method: "PATCH",
        headers: {
          Authorization: `Bearer ${loginResult.idToken}`,
          "Content-Type": "application/json",
          Accept: "application/json",
        },
        body: JSON.stringify({ name: "Updated Test Name" }),
      });

      const stored = (
        await firestore.collection("groups").doc("test_group_1").get()
      ).data();
      expect(stored).not.toHaveProperty("dayduty_notification_enabled");
      expect(stored).not.toHaveProperty("event_notification_enabled");
    });

    describe("カレンダー ID を送った場合", () => {
      it("ほかの項目だけ更新し、カレンダー ID は変えないこと", async () => {
        const response = await app.request("/api/v1/groups/test_group_1", {
          method: "PATCH",
          headers: {
            Authorization: `Bearer ${loginResult.idToken}`,
            "Content-Type": "application/json",
            Accept: "application/json",
          },
          body: JSON.stringify({
            name: "Updated Test Name",
            classes_calendar_id: "other_classes_calendar_id",
            events_calendar_id: "other_events_calendar_id",
          }),
        });
        const body = await response.json();

        expect(response.status).toBe(200);
        expect(body).toMatchObject({
          name: "Updated Test Name",
          classes_calendar_id: "classes_calendar_id",
          events_calendar_id: "events_calendar_id",
        });

        const snapshot = await firestore
          .collection("groups")
          .doc("test_group_1")
          .get();
        expect(snapshot.get("classes_calendar_id")).toBe("classes_calendar_id");
        expect(snapshot.get("events_calendar_id")).toBe("events_calendar_id");
      });

      it("カレンダー ID だけなら400エラーになること", async () => {
        const response = await app.request("/api/v1/groups/test_group_1", {
          method: "PATCH",
          headers: {
            Authorization: `Bearer ${loginResult.idToken}`,
            "Content-Type": "application/json",
            Accept: "application/json",
          },
          body: JSON.stringify({
            classes_calendar_id: "other_classes_calendar_id",
            events_calendar_id: "other_events_calendar_id",
          }),
        });

        expect(response.status).toBe(400);
      });
    });

    describe("グループが存在しない場合", async () => {
      it("404エラーになること", async () => {
        const response = await app.request("/api/v1/groups/test_group_2", {
          method: "PATCH",
          headers: {
            Authorization: `Bearer ${loginResult.idToken}`,
            "Content-Type": "application/json",
            Accept: "application/json",
          },
          body: JSON.stringify({
            name: "Updated Test Name",
            dayduty_start_date: "2099-12-31",
            slack_event_channel_id: "updated_slack_event_channel_id",
          }),
        });

        expect(response.status).toBe(404);
      });
    });

    describe("データが不正な場合", () => {
      describe("データが空の場合", async () => {
        it("400エラーになること", async () => {
          const response = await app.request("/api/v1/groups/test_group_1", {
            method: "PATCH",
            headers: {
              Authorization: `Bearer ${loginResult.idToken}`,
              "Content-Type": "application/json",
              Accept: "application/json",
            },
            body: JSON.stringify({}),
          });

          expect(response.status).toBe(400);
        });
      });

      describe("データの型が異なる場合", () => {
        it("400エラーになること", async () => {
          const response = await app.request("/api/v1/groups/test_group_1", {
            method: "PATCH",
            headers: {
              Authorization: `Bearer ${loginResult.idToken}`,
              "Content-Type": "application/json",
              Accept: "application/json",
            },
            body: JSON.stringify("invalid data"),
          });

          expect(response.status).toBe(400);
        });
      });

      describe("フィールドのデータ型が異なる場合", () => {
        it("400エラーになること", async () => {
          const response = await app.request("/api/v1/groups/test_group_1", {
            method: "PATCH",
            headers: {
              Authorization: `Bearer ${loginResult.idToken}`,
              "Content-Type": "application/json",
              Accept: "application/json",
            },
            body: JSON.stringify({
              name: 123,
            }),
          });

          expect(response.status).toBe(400);
        });
      });

      describe("名前が空白だけの場合", () => {
        it("400エラーになること", async () => {
          const response = await app.request("/api/v1/groups/test_group_1", {
            method: "PATCH",
            headers: {
              Authorization: `Bearer ${loginResult.idToken}`,
              "Content-Type": "application/json",
              Accept: "application/json",
            },
            body: JSON.stringify({ name: "  " }),
          });

          expect(response.status).toBe(400);
        });
      });

      describe("名前が50文字を超える場合", () => {
        it("400エラーになること", async () => {
          const response = await app.request("/api/v1/groups/test_group_1", {
            method: "PATCH",
            headers: {
              Authorization: `Bearer ${loginResult.idToken}`,
              "Content-Type": "application/json",
              Accept: "application/json",
            },
            body: JSON.stringify({ name: "あ".repeat(51) }),
          });

          expect(response.status).toBe(400);
        });
      });

      describe("名前が絵文字で50文字の場合", () => {
        it("前後の空白を除いて更新できること", async () => {
          const name = "👨‍👩‍👧".repeat(50);
          const response = await app.request("/api/v1/groups/test_group_1", {
            method: "PATCH",
            headers: {
              Authorization: `Bearer ${loginResult.idToken}`,
              "Content-Type": "application/json",
              Accept: "application/json",
            },
            body: JSON.stringify({ name: ` ${name} ` }),
          });
          const body = await response.json();

          expect(response.status).toBe(200);
          expect(body.name).toBe(name);
        });
      });

      describe("存在しないフィールドが含まれる場合", () => {
        it("400エラーになること", async () => {
          const response = await app.request("/api/v1/groups/test_group_1", {
            method: "PATCH",
            headers: {
              Authorization: `Bearer ${loginResult.idToken}`,
              "Content-Type": "application/json",
              Accept: "application/json",
            },
            body: JSON.stringify({
              invalid_field: "invalid_field",
            }),
          });

          expect(response.status).toBe(400);
        });
      });
    });

    describe("ユーザーがグループに参加していない場合", () => {
      let user: UserRecord;
      let loginResult: LoginResult;

      beforeEach(async () => {
        user = await auth.createUser({ uid: "test_user_not_in_group_1" });
        loginResult = await login(user);

        return async () => {
          await auth.deleteUser(user.uid);
        };
      });

      it("グループがあることを明かさず、404エラーになること", async () => {
        const response = await app.request("/api/v1/groups/test_group_1", {
          method: "PATCH",
          headers: {
            Authorization: `Bearer ${loginResult.idToken}`,
            "Content-Type": "application/json",
            Accept: "application/json",
          },
          body: JSON.stringify({
            name: "Updated Test Name",
            dayduty_start_date: "2099-12-31",
            slack_event_channel_id: "updated_slack_event_channel_id",
          }),
        });

        expect(response.status).toBe(404);
      });
    });

    describe("更新の権限が無いロールの場合", () => {
      let viewer: UserRecord;
      let viewerLogin: LoginResult;

      beforeEach(async () => {
        viewer = await auth.createUser({ uid: "test_viewer_1" });
        viewerLogin = await login(viewer);
        await grantGroup(viewer.uid, "test_group_1", "roles/group.viewer");

        return async () => {
          await auth.deleteUser(viewer.uid);
        };
      });

      it("403エラーになり、更新されないこと", async () => {
        const response = await app.request("/api/v1/groups/test_group_1", {
          method: "PATCH",
          headers: {
            Authorization: `Bearer ${viewerLogin.idToken}`,
            "Content-Type": "application/json",
            Accept: "application/json",
          },
          body: JSON.stringify({ name: "Updated Test Name" }),
        });

        expect(response.status).toBe(403);

        const snapshot = await firestore
          .collection("groups")
          .doc("test_group_1")
          .get();
        expect(snapshot.get("name")).toBe("Test Group");
      });
    });

    describe("認証情報がない場合", () => {
      it("401エラーになること", async () => {
        const response = await app.request("/api/v1/groups/test_group_1", {
          method: "PATCH",
          headers: {
            "Content-Type": "application/json",
            Accept: "application/json",
          },
          body: JSON.stringify({
            name: "Updated Test Name",
            dayduty_start_date: "2099-12-31",
            slack_event_channel_id: "updated_slack_event_channel_id",
          }),
        });

        expect(response.status).toBe(401);
      });
    });

    describe("認証情報が不正な場合", () => {
      it("401エラーになること", async () => {
        const response = await app.request("/api/v1/groups/test_group_1", {
          method: "PATCH",
          headers: {
            Authorization: "Bearer invalid_token",
            "Content-Type": "application/json",
            Accept: "application/json",
          },
          body: JSON.stringify({
            name: "Updated Test Name",
            dayduty_start_date: "2099-12-31",
            slack_event_channel_id: "updated_slack_event_channel_id",
          }),
        });

        expect(response.status).toBe(401);
      });
    });
  });

  describe.todo("DELETE /api/v1/groups/:id", () => {});
});
