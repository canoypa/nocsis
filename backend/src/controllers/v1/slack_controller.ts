import { Hono } from "hono";
import { describeRoute, resolver, validator } from "hono-openapi";
import { HTTPException } from "hono/http-exception";
import { z } from "zod";

import { firestore } from "../../clients/firebase.js";
import { authentication } from "../../middlewares/authenticate.js";
import {
  type AuthorizedEnv,
  authorize,
  groupOf,
} from "../../middlewares/authorize.js";
import {
  slackLinkPutJsonSchema,
  slackLinkSchema,
  slackLinksSchema,
  slackMembersSchema,
} from "../../resources/v1/slack.js";
import {
  listSlackLinks,
  setSlackLink,
} from "../../services/slack_link_service.js";
import {
  listSlackMembers,
  SlackNotConfiguredError,
} from "../../services/slack_service.js";

/**
 * グループが連携している Slack と、名簿の生徒との結びつけ。
 * 名簿の API は Slack を知らないので、結びつけはここで扱う
 */
export const slackRoutes = new Hono<AuthorizedEnv>();

const groupParamSchema = z.object({
  groupId: z.string().meta({ description: "グループのID" }),
});

const memberParamSchema = groupParamSchema.extend({
  memberId: z.string().meta({ description: "生徒のID" }),
});

const errors = {
  401: { description: "Unauthorized" },
  403: { description: "Forbidden" },
  404: { description: "Not Found" },
  500: { description: "Internal Server Error" },
};

// binding が残ったまま、グループが消えていることがある
const assertGroupExists = async (groupId: string) => {
  const snapshot = await firestore.collection("groups").doc(groupId).get();
  if (!snapshot.exists) {
    throw new HTTPException(404, { message: "グループが存在しません。" });
  }
};

const notConnected = () =>
  new HTTPException(409, { message: "Slack と連携していません。" });

slackRoutes
  .get(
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
    async (c) => {
      const groupId = c.req.param("groupId");
      await assertGroupExists(groupId);

      try {
        return c.json<z.infer<typeof slackMembersSchema>>({
          listable: true,
          items: await listSlackMembers(groupId),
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
          // 通知は送れるので、連携はしている。メンバー ID を手で入れてもらう
          return c.json<z.infer<typeof slackMembersSchema>>({
            listable: false,
            items: [],
          });
        }
        console.error("Slack のメンバーを読めませんでした", { groupId, err });
        throw new HTTPException(502, {
          message: "Slack のメンバーを読めませんでした。",
        });
      }
    },
  )
  .get(
    "/:groupId/slack/links",
    describeRoute({
      description: "名簿の生徒と Slack の人との結びつけを一覧する",
      responses: {
        200: {
          description: "Successful response",
          content: {
            "application/json": { schema: resolver(slackLinksSchema) },
          },
        },
        ...errors,
      },
      security: [{ bearer: [] }],
    }),
    validator("param", groupParamSchema),
    authentication,
    authorize("member.update", groupOf("groupId")),
    async (c) => {
      const groupId = c.req.param("groupId");
      await assertGroupExists(groupId);

      return c.json<z.infer<typeof slackLinksSchema>>({
        items: await listSlackLinks(groupId),
      });
    },
  )
  .put(
    "/:groupId/slack/links/:memberId",
    describeRoute({
      description: "生徒に Slack の人を結びつける。結びついていれば置き換える",
      responses: {
        200: {
          description: "Successful response",
          content: {
            "application/json": { schema: resolver(slackLinkSchema) },
          },
        },
        400: { description: "Bad Request" },
        ...errors,
        409: { description: "ほかの生徒が結びついている Slack の人" },
      },
      security: [{ bearer: [] }],
    }),
    validator("param", memberParamSchema),
    authentication,
    authorize("member.update", groupOf("groupId")),
    validator("json", slackLinkPutJsonSchema),
    async (c) => {
      const { groupId, memberId } = c.req.param();
      const { slackUserId } = c.req.valid("json");
      await assertGroupExists(groupId);

      const link = await setSlackLink(groupId, memberId, slackUserId);
      if (link === "not_found") {
        throw new HTTPException(404, { message: "生徒が存在しません。" });
      }
      if (link === "taken") {
        throw new HTTPException(409, {
          message: "この Slack の人は、ほかの生徒に結びついています。",
        });
      }

      return c.json<z.infer<typeof slackLinkSchema>>(
        link as z.infer<typeof slackLinkSchema>,
      );
    },
  )
  .delete(
    "/:groupId/slack/links/:memberId",
    describeRoute({
      description: "生徒と Slack の人との結びつけを外す",
      responses: {
        204: { description: "外した。結びついていなくても 204" },
        ...errors,
      },
      security: [{ bearer: [] }],
    }),
    validator("param", memberParamSchema),
    authentication,
    authorize("member.update", groupOf("groupId")),
    async (c) => {
      const { groupId, memberId } = c.req.param();
      await assertGroupExists(groupId);

      if ((await setSlackLink(groupId, memberId, null)) === "not_found") {
        throw new HTTPException(404, { message: "生徒が存在しません。" });
      }

      return c.body(null, 204);
    },
  );
