import { getCalendarClient } from "../clients/google_calendar_client.js";

/**
 * 共有先のサービスアカウントで、カレンダーの予定を読めるか。
 * 共有されていないカレンダーも、無いカレンダーも、Google は同じ 404 を返す
 */
export const canReadCalendar = async (calendarId: string): Promise<boolean> => {
  const calendar = await getCalendarClient();
  try {
    await calendar.events.list({ calendarId, maxResults: 1 });
    return true;
  } catch (error) {
    if ((error as { status?: number }).status === 404) return false;
    throw error;
  }
};
