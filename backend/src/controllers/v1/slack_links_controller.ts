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
  slackLinkPutJsonSchema,
  slackLinkSchema,
  slackLinksSchema,
} from "../../resources/v1/slack_links.js";
import {
  listSlackLinks,
  setSlackLink,
} from "../../services/slack_link_service.js";

/**
 * メンバーと Slack の人との結びつけ。
 * メンバーの API は Slack を知らないので、結びつけはここで扱う
 */
export const slackLinksRoutes = new Hono<AuthorizedEnv>();

const groupParamSchema = z.object({
  groupId: z.string().meta({ description: "グループのID" }),
});

const memberParamSchema = groupParamSchema.extend({
  memberId: z.string().meta({ description: "メンバー (生徒か先生) のID" }),
});

const errors = {
  401: { description: "Unauthorized" },
  403: { description: "Forbidden" },
  404: { description: "Not Found" },
  500: { description: "Internal Server Error" },
};

slackLinksRoutes
  .get(
    "/:groupId/slack/links",
    describeRoute({
      description: "メンバーと Slack の人との結びつけを一覧する",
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
    groupExists("groupId"),
    async (c) => {
      const groupId = c.req.param("groupId");

      return c.json<z.infer<typeof slackLinksSchema>>({
        items: await listSlackLinks(groupId),
      });
    },
  )
  .put(
    "/:groupId/slack/links/:memberId",
    describeRoute({
      description:
        "メンバー (生徒か先生) に Slack の人を結びつける。結びついていれば置き換える",
      responses: {
        200: {
          description: "Successful response",
          content: {
            "application/json": { schema: resolver(slackLinkSchema) },
          },
        },
        400: { description: "Bad Request" },
        ...errors,
        409: { description: "ほかのメンバーが結びついている Slack の人" },
      },
      security: [{ bearer: [] }],
    }),
    validator("param", memberParamSchema),
    authentication,
    authorize("member.update", groupOf("groupId")),
    groupExists("groupId"),
    validator("json", slackLinkPutJsonSchema),
    async (c) => {
      const { groupId, memberId } = c.req.param();
      const { slackUserId } = c.req.valid("json");

      const link = await setSlackLink(groupId, memberId, slackUserId);
      if (link === "not_found") {
        throw new HTTPException(404, { message: "メンバーが存在しません。" });
      }
      if (link === "taken") {
        throw new HTTPException(409, {
          message: "この Slack の人は、ほかのメンバーに結びついています。",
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
      description: "メンバーと Slack の人との結びつけを外す",
      responses: {
        204: { description: "外した。結びついていなくても 204" },
        ...errors,
      },
      security: [{ bearer: [] }],
    }),
    validator("param", memberParamSchema),
    authentication,
    authorize("member.update", groupOf("groupId")),
    groupExists("groupId"),
    async (c) => {
      const { groupId, memberId } = c.req.param();

      if ((await setSlackLink(groupId, memberId, null)) === "not_found") {
        throw new HTTPException(404, { message: "メンバーが存在しません。" });
      }

      return c.body(null, 204);
    },
  );
