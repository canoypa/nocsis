import assert from "node:assert";

import type { calendar_v3 as CalendarV3 } from "@googleapis/calendar";
import { Hono } from "hono";
import { describeRoute, resolver, validator } from "hono-openapi";
import { HTTPException } from "hono/http-exception";
import { DateTime } from "luxon";
import { z } from "zod";

import { firestore } from "../../clients/firebase.js";
import { AppConfig } from "../../config/app_config.js";
import { authentication } from "../../middlewares/authenticate.js";
import {
  type AuthorizedEnv,
  authorize,
  groupOf,
} from "../../middlewares/authorize.js";
import { groupExists } from "../../middlewares/group_exists.js";
import { eventInputSchema, eventSchema } from "../../resources/v1/events.js";
import {
  EmptyRecurrenceError,
  OffRecurrenceError,
} from "../../services/event_series.js";
import {
  type EventInput,
  type EventInstance,
  EventNotFoundError,
  EventTooLargeError,
  SingleRecurrenceError,
  createEvent,
  deleteEvent,
  getEvent,
  replaceEvent,
} from "../../services/event_service.js";
import { fetchGoogleCalendarEvents } from "../../services/google_calendar_service.js";
import { toEventTime as parseEventTime } from "../../utils/event_time.js";

const toEventTime = (time: CalendarV3.Schema$EventDateTime | undefined) =>
  time?.dateTime
    ? { dateTime: time.dateTime }
    : { date: time?.date ?? undefined };

export const eventsRoutes = new Hono<AuthorizedEnv>();

const paramSchema = z
  .object({
    groupId: z.string().meta({ description: "グループのID" }),
  })
  .meta({ description: "イベントの一覧を取得する際のパラメータ" });

const querySchema = z
  .object({
    from: z
      .string()
      .datetime({ offset: true })
      .meta({ description: "取得開始日時" }),
    to: z
      .string()
      .datetime({ offset: true })
      .optional()
      .meta({ description: "取得終了日時" }),
    limit: z.coerce
      .number()
      .int()
      .positive({ message: "limitは正の整数である必要があります" })
      .optional()
      .meta({ description: "取得件数上限" }),
  })
  .meta({ description: "イベントの一覧を取得する際のクエリパラメータ" });

const eventsResponseSchema = z
  .object({
    items: z.array(eventSchema).meta({ description: "イベントのリスト" }),
  })
  .meta({ description: "イベントの一覧を取得する際のレスポンス" });
type EventsResponse = z.infer<typeof eventsResponseSchema>;

eventsRoutes.get(
  "/:groupId/events",
  describeRoute({
    description: "イベントの一覧を取得する",
    responses: {
      200: {
        description: "Successful response",
        content: {
          "application/json": { schema: resolver(eventsResponseSchema) },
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
  authorize("group.read", groupOf("groupId")),
  // 権限の無い相手に、クエリの検証結果 (400) を先に返さない
  validator("query", querySchema),
  async (c) => {
    const groupId = c.req.param("groupId");
    const { from: fromStr, to: toStr, limit } = c.req.valid("query");

    const from = DateTime.fromISO(fromStr, { zone: AppConfig.TIMEZONE });
    const to = toStr
      ? DateTime.fromISO(toStr, { zone: AppConfig.TIMEZONE })
      : undefined;

    if (!from.isValid || (to && !to.isValid)) {
      throw new HTTPException(400, {
        message: "日付のフォーマットが正しくありません。",
      });
    }

    // binding が残ったまま、グループが消えていることがある
    const groupSnapshot = await firestore
      .collection("groups")
      .doc(groupId)
      .get();
    if (!groupSnapshot.exists) {
      throw new HTTPException(404, { message: "グループが存在しません。" });
    }

    const group = groupSnapshot.data();
    assert(group);

    const calendarId = group.events_calendar_id;
    if (!calendarId) {
      throw new HTTPException(500, {
        message: "グループにカレンダーIDが設定されていません。",
      });
    }

    const events = await fetchGoogleCalendarEvents(calendarId, {
      singleEvents: true,
      timeMin: from,
      timeMax: to,
      maxResults: limit,
      orderBy: "startTime",
      fields: "items(id,start,end,summary,description,location)",
    });
    assert(events.items, "イベントが存在しません。");

    // 1件の不備で、ほかの予定まで見えなくしない
    const eventItems = events.items.flatMap((item) => {
      const result = eventSchema.safeParse({
        id: item.id,
        startAt: item.start?.dateTime || item.start?.date,
        endAt: item.end?.dateTime || item.end?.date,
        start: toEventTime(item.start),
        end: toEventTime(item.end),
        title: item.summary || "",
        description: item.description,
        location: item.location,
        isAllDay: !item.start?.dateTime, // dateTimeがない場合は終日イベント
      });
      if (!result.success) {
        console.warn(
          JSON.stringify({
            severity: "WARNING",
            message: `イベントを返せないので除きます: ${item.id}`,
            error: result.error.message,
          }),
        );
        return [];
      }
      return [result.data];
    });

    return c.json<EventsResponse>({
      items: eventItems,
    });
  },
);

const toResource = (event: EventInstance): z.infer<typeof eventSchema> => {
  const { start, end } = event;
  return {
    ...event,
    startAt: "date" in start ? start.date : start.dateTime,
    endAt: "date" in end ? end.date : end.dateTime,
    isAllDay: "date" in start,
  };
};

const toInput = ({
  start,
  end,
  ...rest
}: z.infer<typeof eventInputSchema>): EventInput => ({
  ...rest,
  start: parseEventTime(start),
  end: parseEventTime(end),
});

const eventErrors = (err: unknown): never => {
  if (err instanceof EventNotFoundError) {
    throw new HTTPException(404, { message: "イベントがありません。" });
  }
  if (err instanceof EmptyRecurrenceError) {
    throw new HTTPException(400, {
      message: "繰り返しに当たる日が1日もありません。",
    });
  }
  if (err instanceof OffRecurrenceError) {
    throw new HTTPException(400, {
      message: "動かした先の日が、繰り返しに当たりません。",
    });
  }
  if (err instanceof EventTooLargeError) {
    throw new HTTPException(400, {
      message:
        "1回だけ変えた回が多く、これ以上は保存できません。これ以降の回を分けてください。",
    });
  }
  if (err instanceof SingleRecurrenceError) {
    throw new HTTPException(400, {
      message: "この回だけを変えるときは、繰り返しを変えられません。",
    });
  }
  throw err;
};

const eventParamSchema = paramSchema.extend({
  eventId: z.string().meta({
    description: "イベントの ID。繰り返すイベントでは、回の ID",
  }),
});

const scopeQuerySchema = z.object({
  scope: z.enum(["this", "following", "all"]).default("this").meta({
    description:
      "繰り返すイベントのどこまでに当てるか。this: この回だけ。following: この回とこれ以降。all: すべての回",
  }),
});

const eventContent = {
  "application/json": { schema: resolver(eventSchema) },
};

const errorResponses = {
  400: { description: "Bad Request" },
  401: { description: "Unauthorized" },
  403: { description: "Forbidden" },
  404: { description: "Not Found" },
  500: { description: "Internal Server Error" },
};

eventsRoutes.post(
  "/:groupId/events",
  describeRoute({
    description: "イベントを追加する",
    responses: {
      201: {
        description: "追加したイベント。繰り返すときは最初の回",
        content: eventContent,
      },
      ...errorResponses,
    },
    security: [{ bearer: [] }],
  }),
  validator("param", paramSchema),
  authentication,
  authorize("group.update", groupOf("groupId")),
  groupExists("groupId"),
  // 権限の無い相手に、本文の検証結果 (400) を先に返さない
  validator("json", eventInputSchema),
  async (c) => {
    const created = await createEvent(
      c.req.param("groupId"),
      toInput(c.req.valid("json")),
    ).catch(eventErrors);
    return c.json<z.infer<typeof eventSchema>>(toResource(created), 201);
  },
);

eventsRoutes.get(
  "/:groupId/events/:eventId",
  describeRoute({
    description: "イベントを1件取得する。繰り返すイベントでは、その回の中身",
    responses: {
      200: { description: "イベント", content: eventContent },
      ...errorResponses,
    },
    security: [{ bearer: [] }],
  }),
  validator("param", eventParamSchema),
  authentication,
  authorize("group.read", groupOf("groupId")),
  groupExists("groupId"),
  async (c) => {
    const { groupId, eventId } = c.req.param();
    const event = await getEvent(groupId, eventId).catch(eventErrors);
    return c.json<z.infer<typeof eventSchema>>(toResource(event), 200);
  },
);

eventsRoutes.put(
  "/:groupId/events/:eventId",
  describeRoute({
    description:
      "イベントをまるごと置き換える。本文に無い項目は外す。繰り返すイベントの1回だけ (scope=this) を変えるときは、recurrence を付けない。これ以降とすべてを変えるとき、start の日を動かすなら、recurrence に当たる日にする。recurrence を変えると、対象の回にあった、1回だけの変更と取りやめは無くなる",
    responses: {
      200: {
        description: "置き換えたイベント。scope によって ID が変わる",
        content: eventContent,
      },
      ...errorResponses,
    },
    security: [{ bearer: [] }],
  }),
  validator("param", eventParamSchema),
  authentication,
  authorize("group.update", groupOf("groupId")),
  groupExists("groupId"),
  // 権限の無い相手に、クエリと本文の検証結果 (400) を先に返さない
  validator("query", scopeQuerySchema),
  validator("json", eventInputSchema),
  async (c) => {
    const { groupId, eventId } = c.req.param();
    const replaced = await replaceEvent(
      groupId,
      eventId,
      toInput(c.req.valid("json")),
      c.req.valid("query").scope,
    ).catch(eventErrors);
    return c.json<z.infer<typeof eventSchema>>(toResource(replaced), 200);
  },
);

eventsRoutes.delete(
  "/:groupId/events/:eventId",
  describeRoute({
    description: "イベントを削除する",
    responses: { 204: { description: "削除した" }, ...errorResponses },
    security: [{ bearer: [] }],
  }),
  validator("param", eventParamSchema),
  authentication,
  authorize("group.update", groupOf("groupId")),
  groupExists("groupId"),
  validator("query", scopeQuerySchema),
  async (c) => {
    const { groupId, eventId } = c.req.param();
    await deleteEvent(groupId, eventId, c.req.valid("query").scope).catch(
      eventErrors,
    );
    return c.body(null, 204);
  },
);
