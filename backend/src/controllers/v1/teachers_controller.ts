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
  teacherCreateJsonSchema,
  teacherPatchJsonSchema,
  teacherSchema,
  teachersDeleteJsonSchema,
  teachersSchema,
} from "../../resources/v1/teachers.js";
import {
  addTeacher,
  listTeachers,
  removeTeachers,
  renameTeacher,
} from "../../services/teacher_service.js";

export const teachersRoutes = new Hono<AuthorizedEnv>();

const groupParamSchema = z.object({
  groupId: z.string().meta({ description: "グループのID" }),
});

const teacherParamSchema = groupParamSchema.extend({
  teacherId: z.string().meta({ description: "先生のID" }),
});

type TeacherResponse = z.infer<typeof teacherSchema>;
type TeachersResponse = z.infer<typeof teachersSchema>;

const errors = {
  401: { description: "Unauthorized" },
  403: { description: "Forbidden" },
  404: { description: "Not Found" },
  500: { description: "Internal Server Error" },
};

const teacherResponse = (description: string) => ({
  description,
  content: {
    "application/json": { schema: resolver(teacherSchema) },
  },
});

const teachersResponse = (description: string) => ({
  description,
  content: {
    "application/json": { schema: resolver(teachersSchema) },
  },
});

teachersRoutes
  .get(
    "/:groupId/teachers",
    describeRoute({
      description: "グループの先生を名前の順に一覧する",
      responses: {
        200: teachersResponse("Successful response"),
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

      return c.json<TeachersResponse>({ items: await listTeachers(groupId) });
    },
  )
  .post(
    "/:groupId/teachers",
    describeRoute({
      description: "先生を加える",
      responses: {
        201: teacherResponse("加えた先生"),
        400: { description: "Bad Request" },
        ...errors,
      },
      security: [{ bearer: [] }],
    }),
    validator("param", groupParamSchema),
    authentication,
    authorize("member.create", groupOf("groupId")),
    groupExists("groupId"),
    // 権限の無い相手に、本文の検証結果 (400) を先に返さない
    validator("json", teacherCreateJsonSchema),
    async (c) => {
      const groupId = c.req.param("groupId");
      const { name } = c.req.valid("json");

      return c.json<TeacherResponse>(await addTeacher(groupId, name), 201);
    },
  )
  .post(
    "/:groupId/teachers/delete",
    describeRoute({
      description:
        "先生をメンバーから外す。行ごと消し、外のサービスとの結びつけも消す",
      responses: {
        200: teachersResponse("削除した後の先生"),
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
    validator("json", teachersDeleteJsonSchema),
    async (c) => {
      const groupId = c.req.param("groupId");
      const { ids } = c.req.valid("json");

      const teachers = await removeTeachers(groupId, ids);
      if (teachers === "not_found") {
        throw new HTTPException(404, { message: "先生が存在しません。" });
      }

      return c.json<TeachersResponse>({ items: teachers });
    },
  )
  .patch(
    "/:groupId/teachers/:teacherId",
    describeRoute({
      description: "先生の名前を変える",
      responses: {
        200: teacherResponse("Successful response"),
        400: { description: "Bad Request" },
        ...errors,
      },
      security: [{ bearer: [] }],
    }),
    validator("param", teacherParamSchema),
    authentication,
    authorize("member.update", groupOf("groupId")),
    groupExists("groupId"),
    validator("json", teacherPatchJsonSchema),
    async (c) => {
      const { groupId, teacherId } = c.req.param();
      const { name } = c.req.valid("json");

      const teacher = await renameTeacher(groupId, teacherId, name);
      if (!teacher) {
        throw new HTTPException(404, { message: "先生が存在しません。" });
      }

      return c.json<TeacherResponse>(teacher);
    },
  );
