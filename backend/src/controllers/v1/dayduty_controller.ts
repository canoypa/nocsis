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
import {
  DAYDUTY_DAYS_AHEAD_MAX,
  daydutyDaysQuerySchema,
  daydutyDaysResponseSchema,
  daydutyQuerySchema,
  daydutyResponseSchema,
} from "../../resources/v1/dayduty.js";
import { isoDate } from "../../services/dayduty_calc.js";
import {
  getDayduty,
  getDaydutyOfDay,
  GroupNotFoundError,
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
    description: "日付の範囲の日直を、日ごとに分けて取得する",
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
        message: `to は今日から ${DAYDUTY_DAYS_AHEAD_MAX} 日先までにしてください`,
      });
    }

    const days = await getDayduty(groupId, from, to).catch(groupNotFound);

    return c.json<DaydutyDaysResponse>(
      daydutyDaysResponseSchema.parse({ days }),
      200,
    );
  },
);
