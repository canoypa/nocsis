import { getCalendarClient } from "../clients/google_calendar_client.js";

/**
 * 共有先のサービスアカウントで、カレンダーの予定を読めるか。
 * 予定の時間しか見られない共有 (freeBusyReader) では、授業やイベントの名前が出ないので読めないとする
 */
export const canReadCalendar = async (calendarId: string): Promise<boolean> => {
  const calendar = await getCalendarClient();
  try {
    const { data } = await calendar.events.list({ calendarId, maxResults: 1 });
    return ["reader", "writer", "owner"].includes(data.accessRole ?? "");
  } catch (error) {
    // 共有されていないカレンダーも、無いカレンダーも 404 になる。ID の形が違えば 400 になる
    const status = (error as { status?: number }).status;
    if (status === 400 || status === 404) return false;
    throw error;
  }
};
