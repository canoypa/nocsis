import { Hono } from "hono";
import { describeRoute, resolver, validator } from "hono-openapi";
import { HTTPException } from "hono/http-exception";
import { z } from "zod";

import { firestore } from "../../clients/firebase.js";
import { calendarReaderEmail } from "../../clients/google_calendar_client.js";
import { authentication } from "../../middlewares/authenticate.js";
import {
  type AuthorizedEnv,
  authorize,
  groupOf,
} from "../../middlewares/authorize.js";
import {
  groupCalendarPutJsonSchema,
  groupCalendarSchema,
  groupCalendarsSchema,
} from "../../resources/v1/group_calendars.js";
import { canReadCalendar } from "../../services/calendar_access_service.js";

export const groupCalendarsRoutes = new Hono<AuthorizedEnv>();

const paramSchema = z.object({
  groupId: z.string().meta({ description: "グループのID" }),
});

const kindParamSchema = paramSchema.extend({
  kind: z
    .enum(["classes", "events"])
    .meta({ description: "授業 (classes) かイベント (events) か" }),
});

/** カレンダーの種類ごとの、グループのドキュメントの項目 */
const calendarIdField = {
  classes: "classes_calendar_id",
  events: "events_calendar_id",
} as const;

const errors = {
  401: { description: "Unauthorized" },
  403: { description: "Forbidden" },
  404: { description: "Not Found" },
  500: { description: "Internal Server Error" },
};

type GroupCalendar = z.infer<typeof groupCalendarSchema>;
type GroupCalendars = z.infer<typeof groupCalendarsSchema>;

const checkCalendars = async (
  classesCalendarId: string,
  eventsCalendarId: string,
): Promise<GroupCalendars> => {
  const [classesReadable, eventsReadable] = await Promise.all([
    canReadCalendar(classesCalendarId),
    canReadCalendar(eventsCalendarId),
  ]);
  return {
    readerEmail: calendarReaderEmail(),
    classes: { calendarId: classesCalendarId, readable: classesReadable },
    events: { calendarId: eventsCalendarId, readable: eventsReadable },
  };
};

const readGroup = async (groupId: string) => {
  // binding が残ったまま、グループが消えていることがある
  const snapshot = await firestore.collection("groups").doc(groupId).get();
  if (!snapshot.exists) {
    throw new HTTPException(404, { message: "グループが存在しません。" });
  }
  return snapshot;
};

groupCalendarsRoutes
  .get(
    "/:groupId/calendars",
    describeRoute({
      description:
        "グループが読む授業とイベントのカレンダーと、それぞれを今読めるかを取得する",
      responses: {
        200: {
          description: "Successful response",
          content: {
            "application/json": { schema: resolver(groupCalendarsSchema) },
          },
        },
        ...errors,
      },
      security: [{ bearer: [] }],
    }),
    validator("param", paramSchema),
    authentication,
    authorize("group.update", groupOf("groupId")),
    async (c) => {
      const group = await readGroup(c.req.param("groupId"));

      return c.json<GroupCalendars>(
        await checkCalendars(
          group.get("classes_calendar_id"),
          group.get("events_calendar_id"),
        ),
      );
    },
  )
  .put(
    "/:groupId/calendars/:kind",
    describeRoute({
      description:
        "グループが読む授業かイベントのカレンダーを設定する。読めなければ保存しない",
      responses: {
        200: {
          description: "Successful response",
          content: {
            "application/json": { schema: resolver(groupCalendarSchema) },
          },
        },
        400: {
          description: "カレンダーを読めない",
          content: {
            "application/json": { schema: resolver(groupCalendarSchema) },
          },
        },
        ...errors,
      },
      security: [{ bearer: [] }],
    }),
    validator("param", paramSchema),
    authentication,
    authorize("group.update", groupOf("groupId")),
    // 権限の無い相手に、種類や本文の検証結果 (400) を先に返さない
    validator("param", kindParamSchema),
    validator("json", groupCalendarPutJsonSchema),
    async (c) => {
      const group = await readGroup(c.req.param("groupId"));
      const { kind } = c.req.valid("param");
      const { calendarId } = c.req.valid("json");

      const calendar: GroupCalendar = {
        calendarId,
        readable: await canReadCalendar(calendarId),
      };
      if (!calendar.readable) {
        return c.json<GroupCalendar>(calendar, 400);
      }

      await group.ref.update({ [calendarIdField[kind]]: calendarId });

      return c.json<GroupCalendar>(calendar);
    },
  );
