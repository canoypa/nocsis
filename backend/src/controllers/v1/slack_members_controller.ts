import { Hono } from "hono";
import { describeRoute, resolver, validator } from "hono-openapi";
import { HTTPException } from "hono/http-exception";
import { z } from "zod";

import { authentication } from "../../middlewares/authenticate.js";
import {
  type AuthorizedEnv,
  authorize,
  groupOf,
} from "../../middlewares/authorize.js";
import { groupExists } from "../../middlewares/group_exists.js";
import { slackMembersSchema } from "../../resources/v1/slack_members.js";
import {
  listSlackMembers,
  SlackNotConfiguredError,
  UNAUTHENTICATED,
} from "../../services/slack_service.js";

/** グループが連携している Slack のワークスペースの人 */
export const slackMembersRoutes = new Hono<AuthorizedEnv>();

const groupParamSchema = z.object({
  groupId: z.string().meta({ description: "グループのID" }),
});

const errors = {
  401: { description: "Unauthorized" },
  403: { description: "Forbidden" },
  404: { description: "Not Found" },
  500: { description: "Internal Server Error" },
};

const notConnected = () =>
  new HTTPException(409, { message: "Slack と連携していません。" });

slackMembersRoutes.get(
  "/:groupId/slack/members",
  describeRoute({
    description:
      "グループが連携している Slack のワークスペースの全員を一覧する。生徒に結びつける人を選ぶのに使う。Slack のアプリにメンバーを読む権限 (users:read) が無ければ、読めないことを返す",
    responses: {
      200: {
        description: "Successful response",
        content: {
          "application/json": { schema: resolver(slackMembersSchema) },
        },
      },
      ...errors,
      409: {
        description: "Slack と連携していない",
      },
      502: { description: "Slack から読めなかった" },
    },
    security: [{ bearer: [] }],
  }),
  validator("param", groupParamSchema),
  authentication,
  authorize("member.update", groupOf("groupId")),
  groupExists("groupId"),
  async (c) => {
    const groupId = c.req.param("groupId");

    try {
      return c.json<z.infer<typeof slackMembersSchema>>({
        listable: true,
        items: await listSlackMembers(groupId),
      });
    } catch (err) {
      if (err instanceof SlackNotConfiguredError) throw notConnected();
      const slackError = (err as { data?: { error?: unknown } }).data?.error;
      // アプリを外したワークスペースなど、トークンが使えなくなったグループも連携していない
      if (UNAUTHENTICATED.has(String(slackError))) throw notConnected();
      if (slackError === "missing_scope") {
        // 通知は送れるので、連携はしている。メンバー ID を手で入れてもらう
        return c.json<z.infer<typeof slackMembersSchema>>({
          listable: false,
          items: [],
        });
      }
      // err をそのまま書かない。通信の失敗では、送ったリクエストの Authorization ヘッダーまで入る
      console.error("Slack のメンバーを読めませんでした", {
        groupId,
        code: (err as { code?: unknown }).code,
        message: (err as { message?: unknown }).message,
        slackError,
      });
      throw new HTTPException(502, {
        message: "Slack のメンバーを読めませんでした。",
      });
    }
  },
);
