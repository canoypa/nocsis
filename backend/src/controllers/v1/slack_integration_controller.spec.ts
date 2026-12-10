import { randomBytes } from "node:crypto";

import type { UserRecord } from "firebase-admin/auth";
import {
  afterEach,
  beforeEach,
  describe,
  expect,
  it,
  onTestFinished,
  vi,
} from "vitest";

import { clearBindings, grantGroup } from "../../../tests/helpers/bindings.js";
import { type LoginResult, login } from "../../../tests/helpers/users.js";
import { auth, firestore } from "../../clients/firebase.js";
import { app } from "../../routes.js";
import {
  fetchSecret,
  fetchSecretVersion,
} from "../../services/secret_manager_service.js";
import {
  checkSlackToken,
  type SlackTokenCheck,
} from "../../services/slack_service.js";
import {
  readIntegrationToken,
  storeIntegrationToken,
} from "../../services/token_vault_service.js";

// 外部 API の msw はエミュレータと同時に使えないので、Slack と Secret Manager を読むところを差し替える
vi.mock("../../services/slack_service.js", async (importOriginal) => ({
  ...(await importOriginal<typeof import("../../services/slack_service.js")>()),
  checkSlackToken: vi.fn(),
}));
vi.mock("../../services/secret_manager_service.js", () => ({
  fetchSecret: vi.fn(),
  fetchSecretVersion: vi.fn(),
}));

const GROUP_ID = "test_group_slack_integration";
const path = `/api/v1/groups/${GROUP_ID}/slack/integration`;
const TOKEN = "xoxb-1234-5678-abcdef";

const usable: SlackTokenCheck = {
  authenticated: true,
  workspace: {
    id: "T0SAKURA",
    name: "さくら小学校",
    url: "https://sakura.slack.com/",
  },
  botName: "nocsis",
  scopes: {
    chatWrite: true,
    chatWriteCustomize: true,
    usersRead: true,
    channelsRead: false,
    teamRead: false,
  },
};

const otherWorkspace: SlackTokenCheck = {
  ...usable,
  workspace: {
    id: "T0MOMIJI",
    name: "もみじ小学校",
    url: "https://momiji.slack.com/",
  },
};

const withoutChatWrite: SlackTokenCheck = {
  ...usable,
  scopes: { ...usable.scopes, chatWrite: false },
};

afterEach(clearBindings);

/** テストの間だけいる人。途中で落ちても消し、次のテストの createUser を邪魔しない */
const temporaryUser = async (uid: string) => {
  const user = await auth.createUser({ uid });
  onTestFinished(() => auth.deleteUser(uid));
  return user;
};

describe("グループの Slack のボットトークン", () => {
  let admin: UserRecord;
  let adminLogin: LoginResult;

  beforeEach(async () => {
    admin = await auth.createUser({ uid: "test_slack_token_admin" });
    adminLogin = await login(admin);
    await firestore.doc(`groups/${GROUP_ID}`).set({ name: "教室" });
    await grantGroup(admin.uid, GROUP_ID);
    vi.mocked(fetchSecretVersion).mockResolvedValue({
      version: "1",
      value: Buffer.from(randomBytes(32).toString("base64")),
    });
    // Secret Manager に手で入れたトークンは無い (gRPC の NOT_FOUND)
    vi.mocked(fetchSecret).mockRejectedValue(
      Object.assign(new Error("not found"), { code: 5 }),
    );

    return async () => {
      await auth.deleteUser(admin.uid);
      await firestore.doc(`groups/${GROUP_ID}/tokens/slack`).delete();
      await firestore.doc(`groups/${GROUP_ID}`).delete();
    };
  });

  const request = (
    method: string,
    {
      body,
      suffix = "",
      idToken = adminLogin.idToken,
    }: { body?: unknown; suffix?: string; idToken?: string } = {},
  ) =>
    app.request(`${path}${suffix}`, {
      method,
      headers: {
        Authorization: `Bearer ${idToken}`,
        "Content-Type": "application/json",
        Accept: "application/json",
      },
      body: body === undefined ? undefined : JSON.stringify(body),
    });

  describe("GET", () => {
    it("登録していなければ、登録していないことだけを返す", async () => {
      const response = await request("GET");

      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({ registered: false });
      expect(vi.mocked(checkSlackToken)).not.toHaveBeenCalled();
    });

    it("登録していれば、そのトークンを今 Slack に問い合わせた結果を返す", async () => {
      await storeIntegrationToken(GROUP_ID, "slack", {
        token: TOKEN,
        account: "T0SAKURA",
      });
      vi.mocked(checkSlackToken).mockResolvedValue(usable);

      const response = await request("GET");

      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({
        registered: true,
        check: usable,
      });
      expect(vi.mocked(checkSlackToken)).toHaveBeenCalledWith(TOKEN);
    });

    it("Secret Manager に手で入れたトークンも、登録しているとして返す", async () => {
      vi.mocked(fetchSecret).mockResolvedValue(TOKEN);
      vi.mocked(checkSlackToken).mockResolvedValue(usable);

      const response = await request("GET");

      expect(await response.json()).toEqual({
        registered: true,
        check: usable,
      });
    });

    it("Slack に問い合わせられなければ 502 を返す", async () => {
      await storeIntegrationToken(GROUP_ID, "slack", {
        token: TOKEN,
        account: "T0SAKURA",
      });
      vi.mocked(checkSlackToken).mockRejectedValue(
        Object.assign(new Error("An API error occurred: internal_error"), {
          data: { ok: false, error: "internal_error" },
        }),
      );

      const response = await request("GET");

      expect(response.status).toBe(502);
    });

    it("トークンを返さない", async () => {
      await storeIntegrationToken(GROUP_ID, "slack", {
        token: TOKEN,
        account: "T0SAKURA",
      });
      vi.mocked(checkSlackToken).mockResolvedValue(usable);

      const response = await request("GET");

      expect(await response.text()).not.toContain(TOKEN);
    });

    it("グループを見るだけの人には 403 を返す", async () => {
      const viewer = await temporaryUser("test_slack_token_viewer");
      await grantGroup(viewer.uid, GROUP_ID, "roles/group.viewer");

      const response = await request("GET", {
        idToken: (await login(viewer)).idToken,
      });

      expect(response.status).toBe(403);
    });

    it("グループに入っていない人には、グループがあることを明かさず 404 を返す", async () => {
      const outsider = await temporaryUser("test_slack_token_out");

      const response = await request("GET", {
        idToken: (await login(outsider)).idToken,
      });

      expect(response.status).toBe(404);
    });
  });

  describe("POST check", () => {
    it("トークンを Slack に問い合わせた結果を返し、保存しない", async () => {
      vi.mocked(checkSlackToken).mockResolvedValue(withoutChatWrite);

      const response = await request("POST", {
        suffix: "/check",
        body: { token: ` ${TOKEN} ` },
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toEqual(withoutChatWrite);
      expect(vi.mocked(checkSlackToken)).toHaveBeenCalledWith(TOKEN);
      await expect(
        readIntegrationToken(GROUP_ID, "slack"),
      ).resolves.toBeUndefined();
    });

    it("登録しているものと別のワークスペースのトークンなら 409 を返す", async () => {
      await storeIntegrationToken(GROUP_ID, "slack", {
        token: "xoxb-old",
        account: "T0SAKURA",
      });
      vi.mocked(checkSlackToken).mockResolvedValue(otherWorkspace);

      const response = await request("POST", {
        suffix: "/check",
        body: { token: TOKEN },
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toEqual(otherWorkspace);
    });

    it("ボットトークンの形をしていなければ、Slack に問い合わせず 400 を返す", async () => {
      const response = await request("POST", {
        suffix: "/check",
        body: { token: "xoxp-1234-5678" },
      });

      expect(response.status).toBe(400);
      expect(vi.mocked(checkSlackToken)).not.toHaveBeenCalled();
      expect(await response.text()).not.toContain("xoxp-1234-5678");
    });

    it("グループを見るだけの人には、本文を確かめる前に 403 を返す", async () => {
      const viewer = await temporaryUser("test_slack_token_viewer");
      await grantGroup(viewer.uid, GROUP_ID, "roles/group.viewer");

      const response = await request("POST", {
        suffix: "/check",
        body: {},
        idToken: (await login(viewer)).idToken,
      });

      expect(response.status).toBe(403);
    });
  });

  describe("PUT", () => {
    it("Slack が受け付け、chat:write があれば登録し、問い合わせた結果を返す", async () => {
      vi.mocked(checkSlackToken).mockResolvedValue(usable);

      const response = await request("PUT", { body: { token: TOKEN } });

      expect(response.status).toBe(200);
      expect(await response.json()).toEqual(usable);
      await expect(readIntegrationToken(GROUP_ID, "slack")).resolves.toBe(
        TOKEN,
      );
    });

    it("登録していれば置き換える", async () => {
      await storeIntegrationToken(GROUP_ID, "slack", {
        token: "xoxb-old",
        account: "T0SAKURA",
      });
      vi.mocked(checkSlackToken).mockResolvedValue(usable);

      await request("PUT", { body: { token: TOKEN } });

      await expect(readIntegrationToken(GROUP_ID, "slack")).resolves.toBe(
        TOKEN,
      );
    });

    it("登録しているものと別のワークスペースのトークンなら、置き換えず 409 を返す", async () => {
      await storeIntegrationToken(GROUP_ID, "slack", {
        token: "xoxb-old",
        account: "T0SAKURA",
      });
      vi.mocked(checkSlackToken).mockResolvedValue(otherWorkspace);

      const response = await request("PUT", { body: { token: TOKEN } });

      expect(response.status).toBe(409);
      await expect(readIntegrationToken(GROUP_ID, "slack")).resolves.toBe(
        "xoxb-old",
      );
    });

    it("Secret Manager に手で入れたトークンと別のワークスペースのトークンなら、登録せず 409 を返す", async () => {
      vi.mocked(fetchSecret).mockResolvedValue("xoxb-legacy");
      vi.mocked(checkSlackToken).mockImplementation(async (token) =>
        token === "xoxb-legacy" ? usable : otherWorkspace,
      );

      const response = await request("PUT", { body: { token: TOKEN } });

      expect(response.status).toBe(409);
      await expect(
        readIntegrationToken(GROUP_ID, "slack"),
      ).resolves.toBeUndefined();
    });

    it("Secret Manager に手で入れたトークンが Slack に受け付けられなければ、ワークスペースを比べずに登録する", async () => {
      vi.mocked(fetchSecret).mockResolvedValue("xoxb-legacy");
      vi.mocked(checkSlackToken).mockImplementation(async (token) =>
        token === "xoxb-legacy" ? { authenticated: false } : otherWorkspace,
      );

      const response = await request("PUT", { body: { token: TOKEN } });

      expect(response.status).toBe(200);
      await expect(readIntegrationToken(GROUP_ID, "slack")).resolves.toBe(
        TOKEN,
      );
    });

    it("chat:write が無ければ登録せず、問い合わせた結果を 400 で返す", async () => {
      await storeIntegrationToken(GROUP_ID, "slack", {
        token: "xoxb-old",
        account: "T0SAKURA",
      });
      vi.mocked(checkSlackToken).mockResolvedValue(withoutChatWrite);

      const response = await request("PUT", { body: { token: TOKEN } });

      expect(response.status).toBe(400);
      expect(await response.json()).toEqual(withoutChatWrite);
      await expect(readIntegrationToken(GROUP_ID, "slack")).resolves.toBe(
        "xoxb-old",
      );
    });

    it.each(["xoxp-1234-5678", "", "xoxb-"])(
      "ボットトークンの形をしていない %j は Slack に問い合わせず 400 を返し、送られた値を返さない",
      async (token) => {
        const response = await request("PUT", { body: { token } });

        expect(response.status).toBe(400);
        expect(vi.mocked(checkSlackToken)).not.toHaveBeenCalled();
        expect(await response.text()).not.toContain("xoxp-1234-5678");
      },
    );

    it("グループを見るだけの人には、本文を確かめる前に 403 を返す", async () => {
      const viewer = await temporaryUser("test_slack_token_viewer");
      await grantGroup(viewer.uid, GROUP_ID, "roles/group.viewer");

      const response = await request("PUT", {
        body: {},
        idToken: (await login(viewer)).idToken,
      });

      expect(response.status).toBe(403);
    });

    it("Slack が受け付けなければ登録せず、400 を返す", async () => {
      vi.mocked(checkSlackToken).mockResolvedValue({ authenticated: false });

      const response = await request("PUT", { body: { token: TOKEN } });

      expect(response.status).toBe(400);
      expect(await response.json()).toEqual({ authenticated: false });
      await expect(
        readIntegrationToken(GROUP_ID, "slack"),
      ).resolves.toBeUndefined();
    });

    it("グループを見るだけの人には 403 を返し、登録しない", async () => {
      const viewer = await temporaryUser("test_slack_token_viewer");
      await grantGroup(viewer.uid, GROUP_ID, "roles/group.viewer");
      vi.mocked(checkSlackToken).mockResolvedValue(usable);

      const response = await request("PUT", {
        body: { token: TOKEN },
        idToken: (await login(viewer)).idToken,
      });

      expect(response.status).toBe(403);
      await expect(
        readIntegrationToken(GROUP_ID, "slack"),
      ).resolves.toBeUndefined();
    });
  });

  describe("DELETE", () => {
    it("登録を解除する", async () => {
      await storeIntegrationToken(GROUP_ID, "slack", {
        token: TOKEN,
        account: "T0SAKURA",
      });

      const response = await request("DELETE");

      expect(response.status).toBe(204);
      await expect(
        readIntegrationToken(GROUP_ID, "slack"),
      ).resolves.toBeUndefined();
    });

    it("グループの Slack の設定をすべて消す", async () => {
      await storeIntegrationToken(GROUP_ID, "slack", {
        token: TOKEN,
        account: "T0SAKURA",
      });
      await firestore.doc(`groups/${GROUP_ID}`).set({
        name: "教室",
        slack_event_channel_id: "C0GENERAL",
        dayduty_notification_enabled: true,
        event_notification_enabled: true,
      });
      await firestore.doc("classmates/test_slack_student").set({
        group_id: GROUP_ID,
        role: "student",
        stuNo: 1,
        name: "青木 葵",
        slackUserId: "U0LEGACY",
      });
      await firestore.doc("member_links/slack_test_slack_teacher").set({
        group_id: GROUP_ID,
        member_id: "test_slack_teacher",
        provider: "slack",
        external_id: "U0TEACHER",
      });
      onTestFinished(async () => {
        await firestore.doc("classmates/test_slack_student").delete();
        await firestore.doc("member_links/slack_test_slack_teacher").delete();
      });

      const response = await request("DELETE");

      expect(response.status).toBe(204);
      expect((await firestore.doc(`groups/${GROUP_ID}`).get()).data()).toEqual({
        name: "教室",
        slack_event_channel_id: "",
        dayduty_notification_enabled: false,
        event_notification_enabled: false,
      });
      expect(
        (await firestore.doc("classmates/test_slack_student").get()).get(
          "slackUserId",
        ),
      ).toBeUndefined();
      expect(
        (await firestore.doc("member_links/slack_test_slack_teacher").get())
          .exists,
      ).toBe(false);
    });

    it("Secret Manager に手で入れたトークンがあれば、解除せず 409 を返す", async () => {
      await storeIntegrationToken(GROUP_ID, "slack", {
        token: TOKEN,
        account: "T0SAKURA",
      });
      vi.mocked(fetchSecret).mockResolvedValue("xoxb-legacy");

      await firestore
        .doc(`groups/${GROUP_ID}`)
        .update({ slack_event_channel_id: "C0GENERAL" });

      const response = await request("DELETE");

      expect(response.status).toBe(409);
      expect(
        (await firestore.doc(`groups/${GROUP_ID}`).get()).get(
          "slack_event_channel_id",
        ),
      ).toBe("C0GENERAL");
      await expect(readIntegrationToken(GROUP_ID, "slack")).resolves.toBe(
        TOKEN,
      );
    });

    it("登録していなくても 204 を返す", async () => {
      const response = await request("DELETE");

      expect(response.status).toBe(204);
    });

    it("グループを見るだけの人には 403 を返し、解除しない", async () => {
      await storeIntegrationToken(GROUP_ID, "slack", {
        token: TOKEN,
        account: "T0SAKURA",
      });
      const viewer = await temporaryUser("test_slack_token_viewer");
      await grantGroup(viewer.uid, GROUP_ID, "roles/group.viewer");

      const response = await request("DELETE", {
        idToken: (await login(viewer)).idToken,
      });

      expect(response.status).toBe(403);
      await expect(readIntegrationToken(GROUP_ID, "slack")).resolves.toBe(
        TOKEN,
      );
    });
  });
});
