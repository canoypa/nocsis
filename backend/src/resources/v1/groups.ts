import { z } from "zod";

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
    dayduty_start_date: z.string().meta({ description: "日直開始日" }),
    slack_event_channel_id: z
      .string()
      .meta({ description: "Slackイベント通知チャンネルID" }),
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
          // TODO(#2124): マイグレーション (#2157) で全グループに入れた後、必須にする
          .optional()
          .meta({
            $id: "WeatherMunicipality",
            description:
              "地点に選んだ市区町村。まだ選んでいないグループには無い",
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
