import type { calendar_v3 as CalendarV3 } from "@googleapis/calendar";
import { DateTime } from "luxon";

import { AppConfig } from "../config/app_config.js";
import { removeCountdownPattern } from "./countdown_event.js";

export type CalendarEvent = {
  startAt: DateTime;
  endAt: DateTime;
  title: string;
  description: string;
  location: string;
  isAllDay: boolean;
};

/**
 * イベントの日時を DateTime に変換する
 */
const parseEventDate = (
  event: CalendarV3.Schema$Event,
): { start: DateTime; end: DateTime } => {
  const startDate = event.start?.dateTime || event.start?.date;
  const endDate = event.end?.dateTime || event.end?.date;

  if (!startDate || !endDate) {
    throw new Error("startDate or endDate is not found");
  }

  const start = DateTime.fromISO(startDate, { zone: AppConfig.TIMEZONE });
  const end = DateTime.fromISO(endDate, { zone: AppConfig.TIMEZONE });

  return { start, end };
};

export const parseEvents = (
  items: CalendarV3.Schema$Event[],
): CalendarEvent[] => {
  return items.map((v) => {
    const date = parseEventDate(v);

    return {
      startAt: date.start,
      endAt: date.end,
      title: v.summary || "(No title)",
      description: removeCountdownPattern(v.description || ""),
      location: v.location || "",
      isAllDay: v.start?.dateTime === undefined,
    };
  });
};

/** 終日イベントかどうか */
export const isAllDay = (e: CalendarEvent): boolean => {
  return e.isAllDay;
};

/** 日を跨ぐかどうか */
export const isMultipleDays = (e: CalendarEvent): boolean => {
  // 終日イベントの場合、endAt は翌日の 0:00 のため +1 して判定 (雑すぎる)
  return isAllDay(e)
    ? !e.startAt.plus({ days: 1 }).hasSame(e.endAt, "day")
    : !e.startAt.hasSame(e.endAt, "day");
};
