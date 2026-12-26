import type { DateTime } from "luxon";

import { instantOf } from "../utils/event_time.js";
import { removeCountdownPattern } from "./countdown_event.js";
import type { EventContent } from "./event_series.js";

export type CalendarEvent = {
  startAt: DateTime;
  endAt: DateTime;
  title: string;
  description: string;
  location: string;
  isAllDay: boolean;
};

export const toCalendarEvent = ({
  title,
  description = "",
  location = "",
  start,
  end,
}: EventContent): CalendarEvent => ({
  startAt: instantOf(start),
  endAt: instantOf(end),
  title: title || "(No title)",
  description: removeCountdownPattern(description),
  location,
  isAllDay: "date" in start,
});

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
