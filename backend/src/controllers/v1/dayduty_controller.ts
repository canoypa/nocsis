import { Hono } from "hono";
import { describeRoute, resolver, validator } from "hono-openapi";
import { HTTPException } from "hono/http-exception";
import { DateTime } from "luxon";
import { z } from "zod";

import { AppConfig } from "../../config/app_config.js";
import { authentication } from "../../middlewares/authenticate.js";
import {
  type AuthorizedEnv,
  authorize,
  groupOf,
} from "../../middlewares/authorize.js";
import { groupExists } from "../../middlewares/group_exists.js";
import {
  DAYDUTY_DAYS_AHEAD_MAX,
  daydutyDaysQuerySchema,
  daydutyDaysResponseSchema,
  daydutyQuerySchema,
  daydutyRecordCreateJsonSchema,
  daydutyRecordSchema,
  daydutyResponseSchema,
  daydutyRuleJsonSchema,
  daydutyRuleSchema,
  daydutyRulesSchema,
} from "../../resources/v1/dayduty.js";
import { isoDate } from "../../services/dayduty_calc.js";
import {
  createDaydutyRule,
  DaydutyRuleMemberNotFoundError,
  DaydutyRuleNotFoundError,
  deleteDaydutyRule,
  listDaydutyRules,
  replaceDaydutyRule,
} from "../../services/dayduty_rule_service.js";
import {
  DaydutyMemberMismatchError,
  DaydutyNotEditableError,
  DaydutyRecordNotFoundError,
  DaydutyRecordNotUndoableError,
  deleteDaydutyRecord,
  getDaydutyDetails,
  getDaydutyOfDay,
  GroupNotFoundError,
  skipDayduty,
} from "../../services/dayduty_service.js";

export const daydutRoutes = new Hono<AuthorizedEnv>();

const paramSchema = z
  .object({
    groupId: z.string().meta({ description: "グループのID" }),
  })
  .meta({ description: "日直情報を取得する際のパラメータ" });
type DaydutyResponse = z.infer<typeof daydutyResponseSchema>;
type DaydutyDaysResponse = z.infer<typeof daydutyDaysResponseSchema>;

// binding が残ったまま、グループが消えていることがある
const groupNotFound = (err: unknown): never => {
  if (err instanceof GroupNotFoundError) {
    throw new HTTPException(404, { message: "グループが存在しません。" });
  }
  throw err;
};

daydutRoutes.get(
  "/:groupId/dayduty",
  describeRoute({
    description: "日直情報を取得する",
    responses: {
      200: {
        description: "Successful response",
        content: {
          "application/json": { schema: resolver(daydutyResponseSchema) },
        },
      },
      400: {
        description: "Bad Request",
      },
      401: {
        description: "Unauthorized",
      },
      403: {
        description: "Forbidden",
      },
      404: {
        description: "Not Found",
      },
      500: {
        description: "Internal Server Error",
      },
    },
    security: [{ bearer: [] }],
  }),
  validator("param", paramSchema),
  authentication,
  authorize("member.read", groupOf("groupId")),
  // 権限の無い相手に、クエリの検証結果 (400) を先に返さない
  validator("query", daydutyQuerySchema),
  async (c) => {
    const groupId = c.req.param("groupId");
    const { date } = c.req.valid("query");

    const targetDate = date
      ? DateTime.fromISO(date, { zone: AppConfig.TIMEZONE })
      : DateTime.now().setZone(AppConfig.TIMEZONE);

    if (!targetDate.isValid) {
      throw new HTTPException(400, {
        message: "日付のフォーマットが正しくありません。",
      });
    }

    const members = await getDaydutyOfDay(groupId, targetDate).catch(
      groupNotFound,
    );

    if (members.length === 0) {
      throw new HTTPException(500, {
        message: "学生が見つかりません。",
      });
    }

    const validatedResponse = daydutyResponseSchema.parse({
      name: members[0].name,
      members,
    });

    return c.json<DaydutyResponse>(validatedResponse, 200);
  },
);

daydutRoutes.get(
  "/:groupId/dayduty/days",
  describeRoute({
    description: "日付の範囲の日直を取得する",
    responses: {
      200: {
        description: "Successful response",
        content: {
          "application/json": { schema: resolver(daydutyDaysResponseSchema) },
        },
      },
      400: {
        description: "Bad Request",
      },
      401: {
        description: "Unauthorized",
      },
      403: {
        description: "Forbidden",
      },
      404: {
        description: "Not Found",
      },
      500: {
        description: "Internal Server Error",
      },
    },
    security: [{ bearer: [] }],
  }),
  validator("param", paramSchema),
  authentication,
  authorize("member.read", groupOf("groupId")),
  // 権限の無い相手に、クエリの検証結果 (400) を先に返さない
  validator("query", daydutyDaysQuerySchema),
  async (c) => {
    const groupId = c.req.param("groupId");
    const { from, to } = c.req.valid("query");

    const last = isoDate(
      DateTime.now()
        .setZone(AppConfig.TIMEZONE)
        .plus({ days: DAYDUTY_DAYS_AHEAD_MAX }),
    );
    if (to > last) {
      throw new HTTPException(400, {
        message: `to は今日から ${DAYDUTY_DAYS_AHEAD_MAX} 日後までにしてください`,
      });
    }

    const days = await getDaydutyDetails(groupId, from, to).catch(
      groupNotFound,
    );

    return c.json<DaydutyDaysResponse>(
      daydutyDaysResponseSchema.parse({ days }),
      200,
    );
  },
);

const recordParamSchema = paramSchema.extend({
  recordId: z.string().meta({ description: "変更の記録の ID" }),
});

const notEditable = (err: unknown): never => {
  if (err instanceof DaydutyNotEditableError) {
    throw new HTTPException(400, {
      message: "今日より前や確定した日の日直は変えられません。",
    });
  }
  return groupNotFound(err);
};

daydutRoutes.post(
  "/:groupId/dayduty/records",
  describeRoute({
    description: "日直に変更を加える。今は、ある日の日直の今回の番を飛ばす",
    responses: {
      201: {
        description: "加えた変更",
        content: {
          "application/json": { schema: resolver(daydutyRecordSchema) },
        },
      },
      400: { description: "Bad Request。変えられない日" },
      401: { description: "Unauthorized" },
      403: { description: "Forbidden" },
      404: { description: "Not Found" },
      409: {
        description:
          "その人はその日の日直ではない。読んだ後に日直が変わった。何も変えない",
      },
      500: { description: "Internal Server Error" },
    },
    security: [{ bearer: [] }],
  }),
  validator("param", paramSchema),
  authentication,
  authorize("group.update", groupOf("groupId")),
  // 権限の無い相手に、本文の検証結果 (400) を先に返さない
  validator("json", daydutyRecordCreateJsonSchema),
  async (c) => {
    const groupId = c.req.param("groupId");
    const { date, member } = c.req.valid("json");

    const id = await skipDayduty(groupId, {
      date,
      member,
      createdBy: c.get("currentUserId"),
    }).catch((err: unknown) => {
      if (err instanceof DaydutyMemberMismatchError) {
        throw new HTTPException(409, {
          message: "日直が変わっています。読み込み直してください。",
        });
      }
      return notEditable(err);
    });

    return c.json<z.infer<typeof daydutyRecordSchema>>({ id }, 201);
  },
);

daydutRoutes.delete(
  "/:groupId/dayduty/records/:recordId",
  describeRoute({
    description: "日直に加えた変更を取り消す",
    responses: {
      204: { description: "取り消した" },
      400: { description: "Bad Request。今日より前や確定した日の変更" },
      409: {
        description:
          "後から同じ日かそれより先の日に変更を加えている。先にそちらを取り消す",
      },
      401: { description: "Unauthorized" },
      403: { description: "Forbidden" },
      404: { description: "Not Found" },
      500: { description: "Internal Server Error" },
    },
    security: [{ bearer: [] }],
  }),
  validator("param", recordParamSchema),
  authentication,
  authorize("group.update", groupOf("groupId")),
  async (c) => {
    const { groupId, recordId } = c.req.param();

    await deleteDaydutyRecord(groupId, recordId).catch((err: unknown) => {
      if (err instanceof DaydutyRecordNotFoundError) {
        throw new HTTPException(404, { message: "変更がありません。" });
      }
      if (err instanceof DaydutyRecordNotUndoableError) {
        throw new HTTPException(409, {
          message: "後から加えた変更があるため、取り消せません。",
        });
      }
      return notEditable(err);
    });

    return c.body(null, 204);
  },
);

const ruleParamSchema = paramSchema.extend({
  ruleId: z.string().meta({ description: "除外日の ID" }),
});

const ruleErrors = (err: unknown): never => {
  if (err instanceof DaydutyRuleMemberNotFoundError) {
    throw new HTTPException(400, { message: "生徒がいません。" });
  }
  if (err instanceof DaydutyRuleNotFoundError) {
    throw new HTTPException(404, { message: "除外日がありません。" });
  }
  throw err;
};

daydutRoutes.get(
  "/:groupId/dayduty/rules",
  describeRoute({
    description: "生徒ごとの除外日を一覧する",
    responses: {
      200: {
        description: "Successful response",
        content: {
          "application/json": { schema: resolver(daydutyRulesSchema) },
        },
      },
      401: { description: "Unauthorized" },
      403: { description: "Forbidden" },
      404: { description: "Not Found" },
      500: { description: "Internal Server Error" },
    },
    security: [{ bearer: [] }],
  }),
  validator("param", paramSchema),
  authentication,
  authorize("member.read", groupOf("groupId")),
  groupExists("groupId"),
  async (c) => {
    const items = await listDaydutyRules(c.req.param("groupId"));
    return c.json<z.infer<typeof daydutyRulesSchema>>({ items }, 200);
  },
);

daydutRoutes.post(
  "/:groupId/dayduty/rules",
  describeRoute({
    description: "生徒ごとの除外日を加える",
    responses: {
      201: {
        description: "加えた除外日",
        content: {
          "application/json": { schema: resolver(daydutyRuleSchema) },
        },
      },
      400: { description: "Bad Request。生徒がグループにいない" },
      401: { description: "Unauthorized" },
      403: { description: "Forbidden" },
      404: { description: "Not Found" },
      500: { description: "Internal Server Error" },
    },
    security: [{ bearer: [] }],
  }),
  validator("param", paramSchema),
  authentication,
  authorize("group.update", groupOf("groupId")),
  groupExists("groupId"),
  // 権限の無い相手に、本文の検証結果 (400) を先に返さない
  validator("json", daydutyRuleJsonSchema),
  async (c) => {
    const groupId = c.req.param("groupId");
    const rule = c.req.valid("json");

    const created = await createDaydutyRule(groupId, rule).catch(ruleErrors);

    return c.json<z.infer<typeof daydutyRuleSchema>>(created, 201);
  },
);

daydutRoutes.put(
  "/:groupId/dayduty/rules/:ruleId",
  describeRoute({
    description:
      "生徒ごとの除外日をまるごと置き換える。本文に無い項目 (繰り返しなど) は外す",
    responses: {
      200: {
        description: "置き換えた除外日",
        content: {
          "application/json": { schema: resolver(daydutyRuleSchema) },
        },
      },
      400: { description: "Bad Request。生徒がグループにいない" },
      401: { description: "Unauthorized" },
      403: { description: "Forbidden" },
      404: { description: "Not Found" },
      500: { description: "Internal Server Error" },
    },
    security: [{ bearer: [] }],
  }),
  validator("param", ruleParamSchema),
  authentication,
  authorize("group.update", groupOf("groupId")),
  groupExists("groupId"),
  // 権限の無い相手に、本文の検証結果 (400) を先に返さない
  validator("json", daydutyRuleJsonSchema),
  async (c) => {
    const { groupId, ruleId } = c.req.param();
    const rule = c.req.valid("json");

    const replaced = await replaceDaydutyRule(groupId, ruleId, rule).catch(
      ruleErrors,
    );

    return c.json<z.infer<typeof daydutyRuleSchema>>(replaced, 200);
  },
);

daydutRoutes.delete(
  "/:groupId/dayduty/rules/:ruleId",
  describeRoute({
    description: "生徒ごとの除外日を削除する",
    responses: {
      204: { description: "削除した" },
      401: { description: "Unauthorized" },
      403: { description: "Forbidden" },
      404: { description: "Not Found" },
      500: { description: "Internal Server Error" },
    },
    security: [{ bearer: [] }],
  }),
  validator("param", ruleParamSchema),
  authentication,
  authorize("group.update", groupOf("groupId")),
  groupExists("groupId"),
  async (c) => {
    const { groupId, ruleId } = c.req.param();

    await deleteDaydutyRule(groupId, ruleId).catch(ruleErrors);

    return c.body(null, 204);
  },
);
