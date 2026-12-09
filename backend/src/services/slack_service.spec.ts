import { HttpResponse, http } from "msw";
import { describe, expect, it, vi } from "vitest";

import {
  defaultSecrets,
  externalApiServer,
  secretManagerHandler,
  useExternalApiServer,
} from "../../tests/helpers/external_apis.js";
import { listSlackMembers, SlackNotConfiguredError } from "./slack_service.js";

// msw と Firestore エミュレータは一緒に使えないので、画面で登録したトークンは無いことにする
vi.mock("./token_vault_service.js", () => ({
  readToken: vi.fn(async () => undefined),
}));

useExternalApiServer();

const USERS_LIST_URL = "https://slack.com/api/users.list";
const GROUP_ID = "g1";

const withToken = () =>
  externalApiServer.use(
    secretManagerHandler({
      ...defaultSecrets,
      [`group_${GROUP_ID}-slack_token`]: "xoxb-test",
    }),
  );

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
