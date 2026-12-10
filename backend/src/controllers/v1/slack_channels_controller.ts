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
import { slackChannelsSchema } from "../../resources/v1/slack_channels.js";
import {
  listSlackChannels,
  SlackNotConfiguredError,
} from "../../services/slack_service.js";

/** グループが連携している Slack のワークスペースのチャンネル */
export const slackChannelsRoutes = new Hono<AuthorizedEnv>();

const groupParamSchema = z.object({
  groupId: z.string().meta({ description: "グループのID" }),
});

const notConnected = () =>
  new HTTPException(409, { message: "Slack と連携していません。" });

slackChannelsRoutes.get(
  "/:groupId/slack/channels",
  describeRoute({
    description:
      "グループが連携している Slack のワークスペースの公開チャンネルを一覧する。イベントの通知の送り先を選ぶのに使う。Slack のアプリにチャンネルを読む権限 (channels:read) が無ければ、読めないことを返す",
    responses: {
      200: {
        description: "Successful response",
        content: {
          "application/json": { schema: resolver(slackChannelsSchema) },
        },
      },
      401: { description: "Unauthorized" },
      403: { description: "Forbidden" },
      404: { description: "Not Found" },
      409: { description: "Slack と連携していない" },
      500: { description: "Internal Server Error" },
      502: { description: "Slack から読めなかった" },
    },
    security: [{ bearer: [] }],
  }),
  validator("param", groupParamSchema),
  authentication,
  authorize("group.update", groupOf("groupId")),
  groupExists("groupId"),
  async (c) => {
    const groupId = c.req.param("groupId");

    try {
      return c.json<z.infer<typeof slackChannelsSchema>>({
        listable: true,
        items: await listSlackChannels(groupId),
      });
    } catch (err) {
      if (err instanceof SlackNotConfiguredError) throw notConnected();
      const slackError = (err as { data?: { error?: unknown } }).data?.error;
      // アプリを外したワークスペースなど、トークンが使えなくなったグループも連携していない
      if (
        slackError === "invalid_auth" ||
        slackError === "token_revoked" ||
        slackError === "account_inactive"
      ) {
        throw notConnected();
      }
      if (slackError === "missing_scope") {
        // 通知は送れるので、連携はしている。チャンネル ID を手で入れてもらう
        return c.json<z.infer<typeof slackChannelsSchema>>({
          listable: false,
          items: [],
        });
      }
      // err をそのまま書かない。通信の失敗では、送ったリクエストの Authorization ヘッダーまで入る
      console.error("Slack のチャンネルを読めませんでした", {
        groupId,
        code: (err as { code?: unknown }).code,
        slackError,
      });
      throw new HTTPException(502, {
        message: "Slack のチャンネルを読めませんでした。",
      });
    }
  },
);
