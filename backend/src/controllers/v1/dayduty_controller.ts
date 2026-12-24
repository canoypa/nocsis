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
  daydutyAdditionCreateJsonSchema,
  daydutyDaysQuerySchema,
  daydutyDaysResponseSchema,
  daydutyQuerySchema,
  daydutyRecordSchema,
  daydutyResponseSchema,
  daydutyRuleJsonSchema,
  daydutyRulePatchJsonSchema,
  daydutyRuleSchema,
  daydutyRulesSchema,
  daydutyScheduleQuerySchema,
  daydutyScheduleResponseSchema,
  daydutySkipCreateJsonSchema,
  daydutySwapCreateJsonSchema,
} from "../../resources/v1/dayduty.js";
import { isoDate } from "../../services/dayduty_calc.js";
import {
  createDaydutyRule,
  DaydutyRuleMemberNotFoundError,
  DaydutyRuleNotFoundError,
  deleteDaydutyRule,
  listDaydutyRules,
  replaceDaydutyRule,
  setDaydutyRuleEnabled,
} from "../../services/dayduty_rule_service.js";
import {
  addDayduty,
  DaydutyMemberMismatchError,
  DaydutyNotNoDutyDayError,
  DaydutyNotEditableError,
  DaydutyRecordNotFoundError,
  deleteDaydutyRecord,
  getDaydutyDetails,
  getDaydutyOfDay,
  getDaydutySchedule,
  GroupNotFoundError,
  skipDayduty,
  swapDayduty,
  DaydutySwapBlockedError,
} from "../../services/dayduty_service.js";

export const daydutRoutes = new Hono<AuthorizedEnv>();

const paramSchema = z
  .object({
    groupId: z.string().meta({ description: "グループのID" }),
  })
  .meta({ description: "日直情報を取得する際のパラメータ" });
type DaydutyResponse = z.infer<typeof daydutyResponseSchema>;
type DaydutyDaysResponse = z.infer<typeof daydutyDaysResponseSchema>;
type DaydutyScheduleResponse = z.infer<typeof daydutyScheduleResponseSchema>;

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

    // 日直のない日 (土日など) は、誰もいない日直を返す
    const validatedResponse = daydutyResponseSchema.parse({
      name: members[0]?.name ?? "",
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

daydutRoutes.get(
  "/:groupId/dayduty/schedule",
  describeRoute({
    description: "今日からの日直の予定を取得する",
    responses: {
      200: {
        description: "Successful response",
        content: {
          "application/json": {
            schema: resolver(daydutyScheduleResponseSchema),
          },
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
  validator("query", daydutyScheduleQuerySchema),
  async (c) => {
    const rows = await getDaydutySchedule(
      c.req.param("groupId"),
      c.req.valid("query").count,
    ).catch(groupNotFound);

    return c.json<DaydutyScheduleResponse>(
      daydutyScheduleResponseSchema.parse({ rows }),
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

const notChangeable = (err: unknown): never => {
  if (err instanceof DaydutyMemberMismatchError) {
    throw new HTTPException(409, {
      message: "日直が変わっています。読み込み直してください。",
    });
  }
  return notEditable(err);
};

daydutRoutes.post(
  "/:groupId/dayduty/skips",
  describeRoute({
    description:
      "日直の今回の番をスキップする。日付でなく番に効き、前の日が変わって番がずれれば一緒にずれる",
    responses: {
      201: {
        description: "加えた変更",
        content: {
          "application/json": { schema: resolver(daydutyRecordSchema) },
        },
      },
      400: { description: "指定した日が今日より前か、もう確定している" },
      401: { description: "Unauthorized" },
      403: { description: "Forbidden" },
      404: { description: "Not Found" },
      409: {
        description:
          "指定した人が、その日の日直でない (読み込んだ後に日直が変わったときなど)",
      },
      500: { description: "Internal Server Error" },
    },
    security: [{ bearer: [] }],
  }),
  validator("param", paramSchema),
  authentication,
  authorize("group.update", groupOf("groupId")),
  // 権限の無い相手に、本文の検証結果 (400) を先に返さない
  validator("json", daydutySkipCreateJsonSchema),
  async (c) => {
    const groupId = c.req.param("groupId");
    const body = c.req.valid("json");

    const id = await skipDayduty(groupId, {
      date: body.date,
      member: body.member,
      createdBy: c.get("currentUserId"),
    }).catch(notChangeable);

    return c.json<z.infer<typeof daydutyRecordSchema>>({ id }, 201);
  },
);

daydutRoutes.post(
  "/:groupId/dayduty/swaps",
  describeRoute({
    description:
      "2つの日の日直の順番を入れ替える。日付でなく番に効き、前の日が変わって番がずれれば一緒にずれる",
    responses: {
      201: {
        description: "加えた変更",
        content: {
          "application/json": { schema: resolver(daydutyRecordSchema) },
        },
      },
      400: {
        description:
          "指定した日が今日より前か、もう確定している。2つの日が同じ",
      },
      401: { description: "Unauthorized" },
      403: { description: "Forbidden" },
      404: { description: "Not Found" },
      409: {
        description:
          "指定した人が、その日の日直でない (読み込んだ後に日直が変わったときなど)",
      },
      422: {
        description: "入れ替えると、どちらかがその人の日直をしない日に当たる",
      },
      500: { description: "Internal Server Error" },
    },
    security: [{ bearer: [] }],
  }),
  validator("param", paramSchema),
  authentication,
  authorize("group.update", groupOf("groupId")),
  // 権限の無い相手に、本文の検証結果 (400) を先に返さない
  validator("json", daydutySwapCreateJsonSchema),
  async (c) => {
    const groupId = c.req.param("groupId");
    const body = c.req.valid("json");

    const id = await swapDayduty(groupId, {
      date: body.date,
      member: body.member,
      withDate: body.partner.date,
      withMember: body.partner.member,
      createdBy: c.get("currentUserId"),
    }).catch((err: unknown) => {
      if (err instanceof DaydutySwapBlockedError) {
        // 読み直しても通らないので、日直が変わった 409 と分け、ほかの人を選んでもらう
        throw new HTTPException(422, {
          message: "入れ替えると、日直をしない日に当たる人がいます。",
        });
      }
      return notChangeable(err);
    });

    return c.json<z.infer<typeof daydutyRecordSchema>>({ id }, 201);
  },
);

daydutRoutes.post(
  "/:groupId/dayduty/additions",
  describeRoute({
    description: "日直のない日に、その日だけ日直を置く。続きの人が務める",
    responses: {
      201: {
        description: "加えた変更",
        content: {
          "application/json": { schema: resolver(daydutyRecordSchema) },
        },
      },
      400: { description: "指定した日が今日より前か、もう確定している" },
      401: { description: "Unauthorized" },
      403: { description: "Forbidden" },
      404: { description: "Not Found" },
      409: {
        description: "指定した日が、日直のない日でないか、もう日直を置いている",
      },
      500: { description: "Internal Server Error" },
    },
    security: [{ bearer: [] }],
  }),
  validator("param", paramSchema),
  authentication,
  authorize("group.update", groupOf("groupId")),
  // 権限の無い相手に、本文の検証結果 (400) を先に返さない
  validator("json", daydutyAdditionCreateJsonSchema),
  async (c) => {
    const groupId = c.req.param("groupId");
    const { date } = c.req.valid("json");

    const id = await addDayduty(groupId, {
      date,
      createdBy: c.get("currentUserId"),
    }).catch((err: unknown) => {
      if (err instanceof DaydutyNotNoDutyDayError) {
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
      400: {
        description: "スキップした番が、今日より前か確定した日にもう来ている",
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
      return notEditable(err);
    });

    return c.body(null, 204);
  },
);

const ruleParamSchema = paramSchema.extend({
  ruleId: z.string().meta({ description: "日直の決まりの ID" }),
});

const ruleErrors = (err: unknown): never => {
  if (err instanceof DaydutyRuleMemberNotFoundError) {
    throw new HTTPException(400, { message: "生徒がいません。" });
  }
  if (err instanceof DaydutyRuleNotFoundError) {
    throw new HTTPException(404, { message: "日直の決まりがありません。" });
  }
  throw err;
};

daydutRoutes.get(
  "/:groupId/dayduty/rules",
  describeRoute({
    description: "日直の決まり (日直のない日と生徒ごとの除外日) を一覧する",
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
    description: "日直の決まりを加える",
    responses: {
      201: {
        description: "加えた決まり",
        content: {
          "application/json": { schema: resolver(daydutyRuleSchema) },
        },
      },
      400: { description: "指定した生徒がグループにいない" },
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
      "日直の決まりをまるごと置き換える。本文に無い項目 (繰り返しなど) は外す。有効かどうかは変えない",
    responses: {
      200: {
        description: "置き換えた決まり",
        content: {
          "application/json": { schema: resolver(daydutyRuleSchema) },
        },
      },
      400: { description: "指定した生徒がグループにいない" },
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

daydutRoutes.patch(
  "/:groupId/dayduty/rules/:ruleId",
  describeRoute({
    description: "日直の決まりを有効にするか無効にする",
    responses: {
      200: {
        description: "変えた決まり",
        content: {
          "application/json": { schema: resolver(daydutyRuleSchema) },
        },
      },
      400: { description: "決まりの生徒がグループにいない" },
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
  validator("json", daydutyRulePatchJsonSchema),
  async (c) => {
    const { groupId, ruleId } = c.req.param();
    const { enabled } = c.req.valid("json");

    const rule = await setDaydutyRuleEnabled(groupId, ruleId, enabled).catch(
      ruleErrors,
    );

    return c.json<z.infer<typeof daydutyRuleSchema>>(rule, 200);
  },
);

daydutRoutes.delete(
  "/:groupId/dayduty/rules/:ruleId",
  describeRoute({
    description: "日直の決まりを削除する",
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
