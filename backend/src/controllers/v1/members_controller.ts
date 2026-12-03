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
  memberPatchJsonSchema,
  memberSchema,
  membersCreateJsonSchema,
  membersDeleteJsonSchema,
  membersOrderJsonSchema,
  membersSchema,
} from "../../resources/v1/members.js";
import {
  addMembers,
  listMembers,
  MEMBER_LIMIT,
  MemberLimitError,
  removeMembers,
  renameMember,
  reorderMembers,
} from "../../services/member_service.js";

export const membersRoutes = new Hono<AuthorizedEnv>();

const groupParamSchema = z.object({
  groupId: z.string().meta({ description: "グループのID" }),
});

const memberParamSchema = groupParamSchema.extend({
  memberId: z.string().meta({ description: "生徒のID" }),
});

type MemberResponse = z.infer<typeof memberSchema>;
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
  )
  .put(
    "/:groupId/members/order",
    describeRoute({
      description: "生徒を並べ替え、その順に出席番号を振り直す",
      responses: {
        200: membersResponse("並べ替えた後の全員"),
        400: { description: "Bad Request" },
        ...errors,
        409: {
          description:
            "ids がグループの生徒全員と合わない。ほかの人が足したか消した",
        },
      },
      security: [{ bearer: [] }],
    }),
    validator("param", groupParamSchema),
    authentication,
    authorize("member.update", groupOf("groupId")),
    groupExists("groupId"),
    validator("json", membersOrderJsonSchema),
    async (c) => {
      const groupId = c.req.param("groupId");
      const { ids } = c.req.valid("json");

      const members = await reorderMembers(groupId, ids);
      if (members === "mismatch") {
        throw new HTTPException(409, {
          message: "生徒が変わっています。読み込み直してください。",
        });
      }

      return c.json<MembersResponse>({ items: members });
    },
  )
  .post(
    "/:groupId/members/delete",
    describeRoute({
      description:
        "生徒を名簿から外し、残りの出席番号を詰めて振り直す。外した生徒は名前など人を名指す値を消し、抜けた日を付けて残す",
      responses: {
        200: membersResponse("削除した後の全員"),
        400: { description: "Bad Request" },
        ...errors,
        404: { description: "グループが無いか、グループにいない ID がある" },
      },
      security: [{ bearer: [] }],
    }),
    validator("param", groupParamSchema),
    authentication,
    authorize("member.delete", groupOf("groupId")),
    groupExists("groupId"),
    validator("json", membersDeleteJsonSchema),
    async (c) => {
      const groupId = c.req.param("groupId");
      const { ids } = c.req.valid("json");

      const members = await removeMembers(groupId, ids);
      if (members === "not_found") {
        throw new HTTPException(404, {
          message: "生徒が存在しません。",
        });
      }

      return c.json<MembersResponse>({ items: members });
    },
  )
  .patch(
    "/:groupId/members/:memberId",
    describeRoute({
      description: "生徒の名前を変える",
      responses: {
        200: {
          description: "Successful response",
          content: {
            "application/json": { schema: resolver(memberSchema) },
          },
        },
        400: { description: "Bad Request" },
        ...errors,
      },
      security: [{ bearer: [] }],
    }),
    validator("param", memberParamSchema),
    authentication,
    authorize("member.update", groupOf("groupId")),
    groupExists("groupId"),
    validator("json", memberPatchJsonSchema),
    async (c) => {
      const { groupId, memberId } = c.req.param();
      const { name } = c.req.valid("json");

      const member = await renameMember(groupId, memberId, name);
      if (!member) {
        throw new HTTPException(404, { message: "生徒が存在しません。" });
      }

      return c.json<MemberResponse>(member);
    },
  );
