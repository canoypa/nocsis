import { Hono } from "hono";
import { describeRoute, resolver, validator } from "hono-openapi";
import { z } from "zod";

import { authentication } from "../../middlewares/authenticate.js";
import {
  type AuthorizedEnv,
  authorize,
  groupOf,
} from "../../middlewares/authorize.js";
import { groupExists } from "../../middlewares/group_exists.js";
import {
  slackTokenCheckSchema,
  slackTokenJsonSchema,
  slackTokenSchema,
} from "../../resources/v1/slack_token.js";
import {
  checkSlackToken,
  SlackNotConfiguredError,
  slackToken,
} from "../../services/slack_service.js";
import { removeToken, storeToken } from "../../services/token_vault_service.js";

/** グループが通知に使う Slack のボットトークン。トークンそのものは返さない */
export const slackTokenRoutes = new Hono<AuthorizedEnv>();

const paramSchema = z.object({
  groupId: z.string().meta({ description: "グループのID" }),
});

const errors = {
  401: { description: "Unauthorized" },
  403: { description: "Forbidden" },
  404: { description: "Not Found" },
  500: { description: "Internal Server Error" },
};

const checkResponse = (description: string) => ({
  description,
  content: {
    "application/json": { schema: resolver(slackTokenCheckSchema) },
  },
});

const registeredToken = async (groupId: string) => {
  try {
    return await slackToken(groupId);
  } catch (err) {
    if (err instanceof SlackNotConfiguredError) return undefined;
    throw err;
  }
};

slackTokenRoutes
  .get(
    "/:groupId/slack/token",
    describeRoute({
      description:
        "グループが Slack のボットトークンを登録しているかと、登録していれば、そのトークンを今 Slack に問い合わせた結果を取得する",
      responses: {
        200: {
          description: "Successful response",
          content: {
            "application/json": { schema: resolver(slackTokenSchema) },
          },
        },
        ...errors,
      },
      security: [{ bearer: [] }],
    }),
    validator("param", paramSchema),
    authentication,
    authorize("group.update", groupOf("groupId")),
    groupExists("groupId"),
    async (c) => {
      const token = await registeredToken(c.req.param("groupId"));
      if (!token) {
        return c.json<z.infer<typeof slackTokenSchema>>({ registered: false });
      }

      return c.json<z.infer<typeof slackTokenSchema>>({
        registered: true,
        check: await checkSlackToken(token),
      });
    },
  )
  .post(
    "/:groupId/slack/token/check",
    describeRoute({
      description:
        "登録する前に、Slack のボットトークンを Slack に問い合わせる。トークンは保存しない",
      responses: {
        200: checkResponse("Successful response"),
        400: { description: "ボットトークンの形をしていない" },
        ...errors,
      },
      security: [{ bearer: [] }],
    }),
    validator("param", paramSchema),
    authentication,
    authorize("group.update", groupOf("groupId")),
    groupExists("groupId"),
    // 権限の無い相手に、本文の検証結果 (400) を先に返さない
    validator("json", slackTokenJsonSchema),
    async (c) => {
      const { token } = c.req.valid("json");

      return c.json<z.infer<typeof slackTokenCheckSchema>>(
        await checkSlackToken(token),
      );
    },
  )
  .put(
    "/:groupId/slack/token",
    describeRoute({
      description:
        "Slack のボットトークンを登録する。登録していれば置き換える。Slack が受け付けないトークンと、通知を送る権限 (chat:write) が無いトークンは登録しない",
      responses: {
        200: checkResponse("登録した。Slack に問い合わせた結果を返す"),
        400: checkResponse(
          "Slack が受け付けないか、chat:write が無い。Slack に問い合わせた結果を返す。ボットトークンの形をしていないときは本文が無い",
        ),
        ...errors,
      },
      security: [{ bearer: [] }],
    }),
    validator("param", paramSchema),
    authentication,
    authorize("group.update", groupOf("groupId")),
    groupExists("groupId"),
    validator("json", slackTokenJsonSchema),
    async (c) => {
      const { token } = c.req.valid("json");

      const check = await checkSlackToken(token);
      if (!check.authenticated || !check.scopes.chatWrite) {
        return c.json<z.infer<typeof slackTokenCheckSchema>>(check, 400);
      }

      await storeToken(c.req.param("groupId"), "slack", token);

      return c.json<z.infer<typeof slackTokenCheckSchema>>(check);
    },
  )
  .delete(
    "/:groupId/slack/token",
    describeRoute({
      description: "Slack のボットトークンの登録を解除する",
      responses: {
        204: { description: "解除した。登録していなかったときも同じ" },
        ...errors,
      },
      security: [{ bearer: [] }],
    }),
    validator("param", paramSchema),
    authentication,
    authorize("group.update", groupOf("groupId")),
    groupExists("groupId"),
    async (c) => {
      await removeToken(c.req.param("groupId"), "slack");

      return c.body(null, 204);
    },
  );
