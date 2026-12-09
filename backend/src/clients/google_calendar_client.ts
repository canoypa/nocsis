import assert from "node:assert";

import { type calendar_v3 as CalendarV3, calendar } from "@googleapis/calendar";
import { GoogleAuth, Impersonated } from "google-auth-library";

let instance: CalendarV3.Calendar | null = null;

/**
 * カレンダーを読むサービスアカウント。グループの管理者は、このアカウントにカレンダーを共有する
 */
export const calendarReaderEmail = (): string => {
  // 動いているプロジェクトの SA を使う。Staging から本番の SA になりすまさない。
  const projectId =
    process.env.GOOGLE_CLOUD_PROJECT ?? process.env.GCLOUD_PROJECT;
  assert(projectId, "GOOGLE_CLOUD_PROJECT が設定されていません");
  return `events-reader@${projectId}.iam.gserviceaccount.com`;
};

/**
 * Google Calendar API のインスタンスを生成する
 */
export const getCalendarClient = async (): Promise<CalendarV3.Calendar> => {
  if (instance) {
    return instance;
  }

  const sourceClient = await new GoogleAuth({
    scopes: ["https://www.googleapis.com/auth/cloud-platform"],
  }).getClient();
  const authClient = new Impersonated({
    sourceClient,
    targetPrincipal: calendarReaderEmail(),
    targetScopes: ["https://www.googleapis.com/auth/calendar.events.readonly"],
  });
  instance = calendar({ version: "v3", auth: authClient });

  return instance;
};
