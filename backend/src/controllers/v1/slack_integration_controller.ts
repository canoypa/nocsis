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
import {
  slackTokenCheckSchema,
  slackBotTokenJsonSchema,
  slackIntegrationSchema,
} from "../../resources/v1/slack_integration.js";
import {
  checkSlackToken,
  legacySlackToken,
  SlackNotConfiguredError,
  slackToken,
} from "../../services/slack_service.js";
import {
  removeIntegrationToken,
  storeIntegrationToken,
} from "../../services/token_vault_service.js";

/** グループの Slack 連携。通知に使うボットトークンを登録する。トークンそのものは返さない */
export const slackIntegrationRoutes = new Hono<AuthorizedEnv>();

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

// 失敗の詳細 (data) には、送られたトークンがそのまま入る
const tokenJson = validator("json", slackBotTokenJsonSchema, (result, c) => {
  if (!result.success) {
    return c.json(
      { message: "Slack のボットトークン (xoxb-) ではありません。" },
      400,
    );
  }
});

const askSlack = async (token: string) => {
  try {
    return await checkSlackToken(token);
  } catch (err) {
    // err をそのまま書かない。通信の失敗では、送ったリクエストの Authorization ヘッダーまで入る
    console.error("Slack にトークンを問い合わせられませんでした", {
      code: (err as { code?: unknown }).code,
      message: (err as { message?: unknown }).message,
    });
    throw new HTTPException(502, {
      message: "Slack にトークンを問い合わせられませんでした。",
    });
  }
};

const slackUnavailable = {
  502: { description: "Slack に問い合わせられなかった" },
};

const registeredToken = async (groupId: string) => {
  try {
    return await slackToken(groupId);
  } catch (err) {
    if (err instanceof SlackNotConfiguredError) return undefined;
    throw err;
  }
};

slackIntegrationRoutes
  .get(
    "/:groupId/slack/integration",
    describeRoute({
      description:
        "グループが Slack のボットトークンを登録しているかと、登録していれば、そのトークンを今 Slack に問い合わせた結果を取得する",
      responses: {
        200: {
          description: "Successful response",
          content: {
            "application/json": { schema: resolver(slackIntegrationSchema) },
          },
        },
        ...errors,
        ...slackUnavailable,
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
        return c.json<z.infer<typeof slackIntegrationSchema>>({
          registered: false,
        });
      }

      return c.json<z.infer<typeof slackIntegrationSchema>>({
        registered: true,
        check: await askSlack(token),
      });
    },
  )
  .post(
    "/:groupId/slack/integration/check",
    describeRoute({
      description:
        "登録する前に、Slack のボットトークンを Slack に問い合わせる。トークンは保存しない",
      responses: {
        200: checkResponse("Successful response"),
        400: { description: "ボットトークンの形をしていない" },
        ...errors,
        ...slackUnavailable,
      },
      security: [{ bearer: [] }],
    }),
    validator("param", paramSchema),
    authentication,
    authorize("group.update", groupOf("groupId")),
    groupExists("groupId"),
    // 権限の無い相手に、本文の検証結果 (400) を先に返さない
    tokenJson,
    async (c) => {
      const { token } = c.req.valid("json");

      return c.json<z.infer<typeof slackTokenCheckSchema>>(
        await askSlack(token),
      );
    },
  )
  .put(
    "/:groupId/slack/integration",
    describeRoute({
      description:
        "Slack のボットトークンを登録する。登録していれば置き換える。Slack が受け付けないトークンと、通知を送る権限 (chat:write) が無いトークンは登録しない",
      responses: {
        200: checkResponse("登録した。Slack に問い合わせた結果を返す"),
        400: checkResponse(
          "Slack が受け付けないか、chat:write が無い。Slack に問い合わせた結果を返す。ボットトークンの形をしていないときは返さない",
        ),
        ...errors,
        ...slackUnavailable,
      },
      security: [{ bearer: [] }],
    }),
    validator("param", paramSchema),
    authentication,
    authorize("group.update", groupOf("groupId")),
    groupExists("groupId"),
    // 権限の無い相手に、本文の検証結果 (400) を先に返さない
    tokenJson,
    async (c) => {
      const { token } = c.req.valid("json");

      const check = await askSlack(token);
      if (!check.authenticated || !check.scopes.chatWrite) {
        return c.json<z.infer<typeof slackTokenCheckSchema>>(check, 400);
      }

      await storeIntegrationToken(c.req.param("groupId"), "slack", token);

      return c.json<z.infer<typeof slackTokenCheckSchema>>(check);
    },
  )
  .delete(
    "/:groupId/slack/integration",
    describeRoute({
      description: "Slack のボットトークンの登録を解除する",
      responses: {
        204: { description: "解除した。登録していなかったときも同じ" },
        ...errors,
        409: {
          description:
            "Secret Manager に手で入れたトークンがあり、画面からは解除できない",
        },
      },
      security: [{ bearer: [] }],
    }),
    validator("param", paramSchema),
    authentication,
    authorize("group.update", groupOf("groupId")),
    groupExists("groupId"),
    async (c) => {
      const groupId = c.req.param("groupId");
      // TODO(#2116): Secret Manager から読むのをやめたら、この確認も外す
      // 画面で登録したものだけを消すと、手で入れたトークンに黙って戻り、通知が止まらない
      if (await legacySlackToken(groupId)) {
        throw new HTTPException(409, {
          message:
            "Secret Manager に手で入れたトークンがあるので、画面からは解除できません。",
        });
      }

      await removeIntegrationToken(groupId, "slack");

      return c.body(null, 204);
    },
  );
