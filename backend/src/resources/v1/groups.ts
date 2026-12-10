import { z } from "zod";

import { deprecated } from "../../openapi/deprecated.js";
import { countGraphemes } from "../../utils/graphemes.js";

export const groupName = z
  .string()
  .trim()
  .min(1)
  .refine((name) => countGraphemes(name) <= 50, "名前は50文字まで");

export const groupSchema = z
  .object({
    id: z.string().meta({ description: "ID" }),
    name: z.string().meta({ description: "名前" }),
    classes_calendar_id: z.string().meta({ description: "授業カレンダーID" }),
    events_calendar_id: z
      .string()
      .meta({ description: "イベントカレンダーID" }),
    dayduty_start_date: deprecated(
      z
        .string()
        .meta({ description: "日直開始日。日直は開始日を使わずに数える" }),
    ),
    slack_event_channel_id: z
      .string()
      .meta({ description: "Slackイベント通知チャンネルID" }),
    // 項目ができる前のグループは知らせていたので、無ければ知らせる
    dayduty_notification_enabled: z
      .boolean()
      .default(true)
      .meta({ description: "日直を Slack で知らせるか" }),
    event_notification_enabled: z
      .boolean()
      .default(true)
      .meta({ description: "当日のイベントを Slack で知らせるか" }),
    weather_point: z
      .object({
        lat: z.number().meta({ description: "緯度" }),
        lon: z.number().meta({ description: "経度" }),
        municipality: z
          .object({
            code: z
              .string()
              .meta({ description: "全国地方公共団体コード (6桁)" }),
            prefecture: z.string().meta({ description: "都道府県名" }),
            name: z.string().meta({ description: "市区町村名" }),
          })
          .meta({
            $id: "WeatherMunicipality",
            description: "地点の市区町村",
          }),
      })
      .meta({
        $id: "WeatherPoint",
        description: "天気情報を取得する地点",
      }),
  })
  .meta({
    $id: "Group",
    description: "グループ",
  });
