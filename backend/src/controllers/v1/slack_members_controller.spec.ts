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
  listSlackMembers,
  SlackNotConfiguredError,
} from "../../services/slack_service.js";

// 外部 API の msw はエミュレータと同時に使えないので、Slack を読むところを差し替える
vi.mock("../../services/slack_service.js", async (importOriginal) => ({
  ...(await importOriginal<typeof import("../../services/slack_service.js")>()),
  listSlackMembers: vi.fn(),
}));

const GROUP_ID = "test_group_slack";

/** @slack/web-api が Slack の失敗を伝える形 */
const slackFails = (error: string) =>
  vi
    .mocked(listSlackMembers)
    .mockRejectedValue(
      Object.assign(new Error(error), { data: { ok: false, error } }),
    );

afterEach(async () => {
  await clearBindings();
});

describe("Slack のメンバーの一覧", () => {
  let admin: UserRecord;
  let adminLogin: LoginResult;

  const path = `/api/v1/groups/${GROUP_ID}/slack/members`;

  const list = (idToken = adminLogin.idToken) =>
    app.request(path, {
      headers: {
        Authorization: `Bearer ${idToken}`,
        Accept: "application/json",
      },
    });

  beforeEach(async () => {
    admin = await auth.createUser({ uid: "test_slack_admin" });
    adminLogin = await login(admin);
    await firestore.doc(`groups/${GROUP_ID}`).set({ name: "教室" });
    await grantGroup(admin.uid, GROUP_ID);

    return async () => {
      await auth.deleteUser(admin.uid);
      await firestore.doc(`groups/${GROUP_ID}`).delete();
    };
  });

  it("ワークスペースの人を返す", async () => {
    vi.mocked(listSlackMembers).mockResolvedValue([
      { slackUserId: "U01", displayName: "たろう", realName: "生徒 太郎" },
    ]);

    const response = await list();

    expect(response.status).toBe(200);
    expect(vi.mocked(listSlackMembers)).toHaveBeenCalledWith(GROUP_ID);
    expect(await response.json()).toEqual({
      listable: true,
      items: [
        { slackUserId: "U01", displayName: "たろう", realName: "生徒 太郎" },
      ],
    });
  });

  it("トークンが無ければ 409 を返す", async () => {
    vi.mocked(listSlackMembers).mockRejectedValue(
      new SlackNotConfiguredError(),
    );

    expect((await list()).status).toBe(409);
  });

  it("トークンが使えなくなっていれば 409 を返す", async () => {
    slackFails("token_revoked");

    expect((await list()).status).toBe(409);
  });

  it("メンバーを読む権限が無ければ、読めないことを返す", async () => {
    slackFails("missing_scope");

    const response = await list();

    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({ listable: false, items: [] });
  });

  it("トークンが期限切れなら 409 を返す", async () => {
    slackFails("token_expired");

    expect((await list()).status).toBe(409);
  });

  it("通信に失敗しても、送ったトークンをログに書かない", async () => {
    const error = vi.spyOn(console, "error").mockImplementation(() => {});
    onTestFinished(() => error.mockRestore());
    vi.mocked(listSlackMembers).mockRejectedValue(
      Object.assign(new Error("A request error occurred: ECONNRESET"), {
        code: "slack_webapi_request_error",
        original: {
          config: { headers: { Authorization: "Bearer xoxb-secret" } },
        },
      }),
    );

    expect((await list()).status).toBe(502);
    expect(error).toHaveBeenCalledWith(
      "Slack のメンバーを読めませんでした",
      expect.objectContaining({ code: "slack_webapi_request_error" }),
    );
    expect(JSON.stringify(error.mock.calls)).not.toContain("xoxb-secret");
  });

  it("ほかの失敗は 502 を返す", async () => {
    slackFails("fatal_error");

    expect((await list()).status).toBe(502);
  });

  it("member.update を持たない相手には 403 を返す", async () => {
    const display = await auth.createUser({ uid: "test_slack_display" });
    const displayLogin = await login(display);
    await grantGroup(display.uid, GROUP_ID, "roles/group.display");

    expect((await list(displayLogin.idToken)).status).toBe(403);
    await auth.deleteUser(display.uid);
  });
});
