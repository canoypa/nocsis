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
  membersCreateJsonSchema,
  membersSchema,
} from "../../resources/v1/members.js";
import {
  addMembers,
  listMembers,
  MEMBER_LIMIT,
  MemberLimitError,
} from "../../services/member_service.js";

export const membersRoutes = new Hono<AuthorizedEnv>();

const groupParamSchema = z.object({
  groupId: z.string().meta({ description: "グループのID" }),
});

type MembersResponse = z.infer<typeof membersSchema>;

const errors = {
  401: { description: "Unauthorized" },
  403: { description: "Forbidden" },
  404: { description: "Not Found" },
  500: { description: "Internal Server Error" },
};

const membersResponse = (description: string) => ({
  description,
  content: {
    "application/json": { schema: resolver(membersSchema) },
  },
});

membersRoutes
  .get(
    "/:groupId/members",
    describeRoute({
      description: "グループの生徒を出席番号の順に一覧する",
      responses: {
        200: membersResponse("Successful response"),
        ...errors,
      },
      security: [{ bearer: [] }],
    }),
    validator("param", groupParamSchema),
    authentication,
    authorize("member.read", groupOf("groupId")),
    groupExists("groupId"),
    async (c) => {
      const groupId = c.req.param("groupId");

      return c.json<MembersResponse>({ items: await listMembers(groupId) });
    },
  )
  .post(
    "/:groupId/members",
    describeRoute({
      description: "生徒を末尾に加える。名前の順に、続きの出席番号を振る",
      responses: {
        201: membersResponse("加えた生徒"),
        400: { description: "Bad Request" },
        ...errors,
        409: { description: `加えると生徒が${MEMBER_LIMIT}人を超える` },
      },
      security: [{ bearer: [] }],
    }),
    validator("param", groupParamSchema),
    authentication,
    authorize("member.create", groupOf("groupId")),
    groupExists("groupId"),
    // 権限の無い相手に、本文の検証結果 (400) を先に返さない
    validator("json", membersCreateJsonSchema),
    async (c) => {
      const groupId = c.req.param("groupId");
      const { names } = c.req.valid("json");

      try {
        return c.json<MembersResponse>(
          { items: await addMembers(groupId, names) },
          201,
        );
      } catch (err) {
        if (err instanceof MemberLimitError)
          throw new HTTPException(409, {
            message: `生徒は${MEMBER_LIMIT}人までです。`,
          });
        throw err;
      }
    },
  );
