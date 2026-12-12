import { HttpResponse, http } from "msw";
import { beforeEach, describe, expect, it, vi } from "vitest";

import {
  externalApiServer,
  useExternalApiServer,
} from "../../tests/helpers/external_apis.js";
import {
  checkSlackToken,
  listSlackChannels,
  listSlackMembers,
  SlackNotConfiguredError,
} from "./slack_service.js";
import { readIntegrationToken } from "./token_vault_service.js";

// msw と Firestore エミュレータは一緒に使えないので、画面で登録したトークンを読むところを差し替える
vi.mock("./token_vault_service.js", () => ({
  readIntegrationToken: vi.fn(),
}));

beforeEach(() => {
  vi.mocked(readIntegrationToken).mockResolvedValue(undefined);
});

useExternalApiServer();

const USERS_LIST_URL = "https://slack.com/api/users.list";
const GROUP_ID = "g1";

const withToken = () =>
  vi.mocked(readIntegrationToken).mockResolvedValue("xoxb-test");

describe("listSlackMembers", () => {
  it("ページをまたいで読み、通知を受け取れない無効の人とボットを除く", async () => {
    withToken();
    const cursors: (string | null)[] = [];
    let authorization: string | null = null;
    externalApiServer.use(
      http.post(USERS_LIST_URL, async ({ request }) => {
        authorization = request.headers.get("authorization");
        const cursor = new URLSearchParams(await request.text()).get("cursor");
        cursors.push(cursor);
        if (!cursor) {
          return HttpResponse.json({
            ok: true,
            members: [
              {
                id: "U01",
                profile: {
                  real_name: "生徒 一郎",
                  display_name: "いち",
                  image_72: "https://avatars.slack-edge.com/u01_72.png",
                },
              },
              { id: "U02", profile: { real_name: "", display_name: "じろう" } },
              { id: "U03", is_admin: true, profile: { real_name: "先生" } },
              {
                id: "U04",
                is_restricted: true,
                profile: { real_name: "保護者" },
              },
            ],
            response_metadata: { next_cursor: "next" },
          });
        }
        return HttpResponse.json({
          ok: true,
          members: [
            {
              id: "U05",
              is_invited_user: true,
              profile: { real_name: "生徒 五郎" },
            },
            {
              id: "U06",
              deleted: true,
              profile: { real_name: "転校した 生徒" },
            },
            { id: "B01", is_bot: true, profile: { real_name: "ボット" } },
            { id: "USLACKBOT", profile: { real_name: "Slackbot" } },
          ],
          response_metadata: { next_cursor: "" },
        });
      }),
    );

    const members = await listSlackMembers(GROUP_ID);

    expect(authorization).toBe("Bearer xoxb-test");
    expect(cursors).toEqual([null, "next"]);
    expect(members).toEqual([
      {
        slackUserId: "U01",
        displayName: "いち",
        realName: "生徒 一郎",
        image: "https://avatars.slack-edge.com/u01_72.png",
      },
      {
        slackUserId: "U02",
        displayName: "じろう",
        realName: "",
      },
      {
        slackUserId: "U03",
        displayName: "先生",
        realName: "先生",
      },
      {
        slackUserId: "U04",
        displayName: "保護者",
        realName: "保護者",
      },
      {
        slackUserId: "U05",
        displayName: "生徒 五郎",
        realName: "生徒 五郎",
      },
    ]);
  });

  it("トークンが無ければ、連携していないことを伝える", async () => {
    await expect(listSlackMembers(GROUP_ID)).rejects.toBeInstanceOf(
      SlackNotConfiguredError,
    );
  });

  it("権限が足りなければ、Slack の missing_scope を伝える", async () => {
    withToken();
    externalApiServer.use(
      http.post(USERS_LIST_URL, () =>
        HttpResponse.json({ ok: false, error: "missing_scope" }),
      ),
    );

    await expect(listSlackMembers(GROUP_ID)).rejects.toMatchObject({
      data: { error: "missing_scope" },
    });
  });
});

describe("listSlackChannels", () => {
  const CONVERSATIONS_LIST_URL = "https://slack.com/api/conversations.list";

  it("アーカイブしたものを除いた公開チャンネルを、ページをまたいで読む", async () => {
    withToken();
    const requests: URLSearchParams[] = [];
    externalApiServer.use(
      http.post(CONVERSATIONS_LIST_URL, async ({ request }) => {
        const params = new URLSearchParams(await request.text());
        requests.push(params);
        if (!params.get("cursor")) {
          return HttpResponse.json({
            ok: true,
            channels: [{ id: "C01", name: "general", is_member: true }],
            response_metadata: { next_cursor: "next" },
          });
        }
        return HttpResponse.json({
          ok: true,
          channels: [{ id: "C02", name: "random" }],
          response_metadata: { next_cursor: "" },
        });
      }),
    );

    await expect(listSlackChannels(GROUP_ID)).resolves.toEqual([
      { id: "C01", name: "general" },
      { id: "C02", name: "random" },
    ]);
    expect(requests.map((params) => params.get("cursor"))).toEqual([
      null,
      "next",
    ]);
    expect(requests[0]?.get("types")).toBe("public_channel");
    expect(requests[0]?.get("exclude_archived")).toBe("true");
  });

  it("権限が足りなければ、Slack の missing_scope を伝える", async () => {
    withToken();
    externalApiServer.use(
      http.post(CONVERSATIONS_LIST_URL, () =>
        HttpResponse.json({ ok: false, error: "missing_scope" }),
      ),
    );

    await expect(listSlackChannels(GROUP_ID)).rejects.toMatchObject({
      data: { error: "missing_scope" },
    });
  });
});

describe("checkSlackToken", () => {
  const AUTH_TEST_URL = "https://slack.com/api/auth.test";
  const TEAM_INFO_URL = "https://slack.com/api/team.info";

  const authTest = (scopes: string) =>
    http.post(AUTH_TEST_URL, () =>
      HttpResponse.json(
        {
          ok: true,
          team: "さくら小学校",
          team_id: "T0SAKURA",
          url: "https://sakura-shogakko.slack.com/",
          user: "nocsis",
        },
        { headers: { "x-oauth-scopes": scopes } },
      ),
    );

  it("ワークスペースとボットと、Nocsis が使う権限のそれぞれを持つかを返す", async () => {
    externalApiServer.use(
      authTest("chat:write,chat:write.customize,users:read,commands"),
    );

    await expect(checkSlackToken("xoxb-test")).resolves.toEqual({
      authenticated: true,
      workspace: {
        id: "T0SAKURA",
        name: "さくら小学校",
        url: "https://sakura-shogakko.slack.com/",
      },
      botName: "nocsis",
      scopes: {
        chatWrite: true,
        chatWriteCustomize: true,
        usersRead: true,
        channelsRead: false,
        teamRead: false,
      },
    });
  });

  it("team:read があれば、ワークスペースのアイコンを返す", async () => {
    externalApiServer.use(
      authTest("chat:write,team:read"),
      http.post(TEAM_INFO_URL, () =>
        HttpResponse.json({
          ok: true,
          team: {
            icon: { image_68: "https://avatars.slack-edge.com/team_68.png" },
          },
        }),
      ),
    );

    const check = await checkSlackToken("xoxb-test");

    expect(check).toMatchObject({
      workspace: { icon: "https://avatars.slack-edge.com/team_68.png" },
    });
  });

  it("アイコンを読めなくても、ほかの結果を返す", async () => {
    externalApiServer.use(
      authTest("chat:write,team:read"),
      http.post(TEAM_INFO_URL, () =>
        HttpResponse.json({ ok: false, error: "ratelimited" }),
      ),
    );

    const check = await checkSlackToken("xoxb-test");

    expect(check).toEqual({
      authenticated: true,
      workspace: {
        id: "T0SAKURA",
        name: "さくら小学校",
        url: "https://sakura-shogakko.slack.com/",
      },
      botName: "nocsis",
      scopes: {
        chatWrite: true,
        chatWriteCustomize: false,
        usersRead: false,
        channelsRead: false,
        teamRead: true,
      },
    });
  });

  it.each(["invalid_auth", "token_revoked", "account_inactive"])(
    "Slack が %s を返すトークンは使えないと返す",
    async (error) => {
      externalApiServer.use(
        http.post(AUTH_TEST_URL, () => HttpResponse.json({ ok: false, error })),
      );

      await expect(checkSlackToken("xoxb-test")).resolves.toEqual({
        authenticated: false,
      });
    },
  );

  it("トークンと関係ない失敗は投げる", async () => {
    externalApiServer.use(
      http.post(AUTH_TEST_URL, () =>
        HttpResponse.json({ ok: false, error: "internal_error" }),
      ),
    );

    await expect(checkSlackToken("xoxb-test")).rejects.toMatchObject({
      data: { error: "internal_error" },
    });
  });
});
