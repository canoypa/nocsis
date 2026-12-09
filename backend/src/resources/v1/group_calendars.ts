import { z } from "zod";

const calendarId = z.string().trim().min(1).max(1024);

export const groupCalendarSchema = z
  .object({
    calendarId: z.string().meta({ description: "Google カレンダーの ID" }),
    readable: z.boolean().meta({
      description:
        "共有先のサービスアカウントで、このカレンダーの予定を読めるか",
    }),
  })
  .meta({
    $id: "GroupCalendar",
    description: "グループが読む Google カレンダー",
  });

export const groupCalendarsSchema = z
  .object({
    readerEmail: z.string().meta({
      description: "カレンダーを共有する先のサービスアカウント",
    }),
    classes: groupCalendarSchema.meta({ description: "授業のカレンダー" }),
    events: groupCalendarSchema.meta({ description: "イベントのカレンダー" }),
  })
  .meta({
    $id: "GroupCalendars",
    description: "グループが読む授業とイベントの Google カレンダー",
  });

export const groupCalendarsPutJsonSchema = z
  .object({
    classesCalendarId: calendarId.meta({
      description: "授業のカレンダーの ID",
    }),
    eventsCalendarId: calendarId.meta({
      description: "イベントのカレンダーの ID",
    }),
  })
  .meta({
    $id: "GroupCalendarsPutJson",
    description: "グループが読むカレンダーを設定するのに使う JSON データ",
  });
