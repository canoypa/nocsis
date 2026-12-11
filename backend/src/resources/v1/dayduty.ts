import { z } from "zod";

export const daydutyQuerySchema = z.object({
  date: z.string().datetime({ offset: true }).optional().meta({
    description: "日直を取得する日付（ISO形式、省略時は今日）",
    example: "2024-01-01T00:00:00+09:00",
  }),
});

export const daydutyResponseSchema = z
  .object({
    name: z.string().meta({ description: "名前" }),
    members: z
      .array(
        z.object({
          id: z.string().meta({ description: "生徒の ID" }),
          name: z.string().meta({ description: "名前" }),
        }),
      )
      .meta({ description: "その日の日直。いない日は空" }),
  })
  .meta({
    $id: "Dayduty",
    description: "日直",
  });

/** 一度に返す日数の上限。長い休みをはさんでも、休み明けまで1回で読める */
export const DAYDUTY_DAYS_MAX = 100;

/** 読める最後の日の、今日からの日数。先の日ほど、今日から1日ずつ数える計算が長くなる */
export const DAYDUTY_DAYS_AHEAD_MAX = 366;

export const daydutyDaysQuerySchema = z
  .object({
    from: z.iso.date().meta({
      description: "最初の日 (YYYY-MM-DD)",
      example: "2026-12-11",
    }),
    to: z.iso.date().meta({
      description: `最後の日 (YYYY-MM-DD)。最初の日から ${DAYDUTY_DAYS_MAX} 日分まで、今日から ${DAYDUTY_DAYS_AHEAD_MAX} 日先まで`,
      example: "2026-12-24",
    }),
  })
  .refine(({ from, to }) => from <= to, {
    path: ["to"],
    message: "最後の日は最初の日より前にできません。",
  })
  .refine(
    ({ from, to }) =>
      (Date.parse(to) - Date.parse(from)) / 86_400_000 < DAYDUTY_DAYS_MAX,
    { path: ["to"], message: `${DAYDUTY_DAYS_MAX} 日分までです。` },
  );

export const daydutyDaysResponseSchema = z
  .object({
    days: z
      .array(
        z.object({
          date: z.iso.date().meta({ description: "日付 (YYYY-MM-DD)" }),
          members: z
            .array(
              z.object({
                id: z.string().meta({ description: "生徒の ID" }),
                name: z.string().meta({ description: "名前" }),
              }),
            )
            .meta({ description: "その日の日直。いない日は空" }),
        }),
      )
      .meta({ description: "最初の日から最後の日まで、1日ずつ" }),
  })
  .meta({
    $id: "DaydutyDays",
    description: "日付の範囲の日直",
  });
