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
  groupCalendarsPutJsonSchema,
  groupCalendarsSchema,
} from "../../resources/v1/group_calendars.js";
import { canReadCalendar } from "../../services/calendar_access_service.js";

export const groupCalendarsRoutes = new Hono<AuthorizedEnv>();

const paramSchema = z.object({
  groupId: z.string().meta({ description: "グループのID" }),
});

const errors = {
  401: { description: "Unauthorized" },
  403: { description: "Forbidden" },
  404: { description: "Not Found" },
  500: { description: "Internal Server Error" },
};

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
    "/:groupId/calendars",
    describeRoute({
      description:
        "グループが読む授業とイベントのカレンダーを設定する。どちらかが読めなければ、どちらも保存しない",
      responses: {
        200: {
          description: "Successful response",
          content: {
            "application/json": { schema: resolver(groupCalendarsSchema) },
          },
        },
        400: {
          description: "読めないカレンダーがある。それぞれを読めるかを返す",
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
    // 権限の無い相手に、本文の検証結果 (400) を先に返さない
    validator("json", groupCalendarsPutJsonSchema),
    async (c) => {
      const group = await readGroup(c.req.param("groupId"));
      const { classesCalendarId, eventsCalendarId } = c.req.valid("json");

      const calendars = await checkCalendars(
        classesCalendarId,
        eventsCalendarId,
      );
      if (!calendars.classes.readable || !calendars.events.readable) {
        return c.json<GroupCalendars>(calendars, 400);
      }

      await group.ref.update({
        classes_calendar_id: classesCalendarId,
        events_calendar_id: eventsCalendarId,
      });

      return c.json<GroupCalendars>(calendars);
    },
  );
