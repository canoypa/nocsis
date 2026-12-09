import type { calendar_v3 } from "@googleapis/calendar";
import { DateTime } from "luxon";
import { z } from "zod";

import { AppConfig } from "../config/app_config.js";
import { fetchGoogleCalendarEvents } from "./google_calendar_service.js";

export const fetchCountdownEvents = async (
  calendarId: string,
): Promise<calendar_v3.Schema$Events> => {
  const events = await fetchGoogleCalendarEvents(calendarId, {
    q: "countdown",
  });

  return events;
};

/**
 * カウントダウンのパターン
 * event.description に設定される
 */
export const COUNTDOWN_PATTERN =
  /^countdown(\.before=(?<before>\d+)(?<unit>day|month))?$/m;

const COUNTDOWN_OPTION_SCHEMA = z.object({
  before: z.coerce.number().int().optional(),
  unit: z.enum(["day", "month"]).optional(),
});

type CountDownMatch = z.infer<typeof COUNTDOWN_OPTION_SCHEMA>;
export const matchCountdownPattern = (
  description: string,
): CountDownMatch | null => {
  const match = description.match(COUNTDOWN_PATTERN);

  if (!match) return null;

  const result = COUNTDOWN_OPTION_SCHEMA.safeParse(match.groups);
  if (!result.success) return null;

  return result.data;
};

export const isCountdownTarget = (
  event: calendar_v3.Schema$Event,
  timestampArg: DateTime,
): boolean => {
  if (!event.description) return false;

  const match = matchCountdownPattern(event.description);
  if (!match) return false;

  const timestamp = timestampArg.startOf("day");

  const startDate = event.start?.dateTime || event.start?.date;
  if (!startDate) {
    throw new Error("startDate or date is not found");
  }

  const eventStartDate = DateTime.fromISO(startDate, {
    zone: AppConfig.TIMEZONE,
  }).startOf("day");

  // オプションが指定されている場合
  if (match.before && match.unit) {
    const countdownStartDate = eventStartDate.minus({
      [match.unit]: match.before,
    });

    // カウントダウン開始日より前の場合、カウントダウン対象ではない
    const isBeforeCountdownStart =
      countdownStartDate.diff(timestamp, "days").days > 0;
    if (isBeforeCountdownStart) {
      return false;
    }
  }

  // イベント以前日より前の場合、カウントダウン対象
  const isBeforeEventStart = eventStartDate.diff(timestamp, "days").days > 0;
  return isBeforeEventStart;
};

export const removeCountdownPattern = (text: string): string => {
  return text.replace(COUNTDOWN_PATTERN, "").trim();
};
