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

/** 1回で取得できる日数の上限 */
export const DAYDUTY_DAYS_MAX = 100;

/** 取得できる日付の上限が、今日から何日後か。先の日ほど計算が長くなる */
export const DAYDUTY_DAYS_AHEAD_MAX = 366;

export const daydutyDaysQuerySchema = z
  .object({
    from: z.iso.date().meta({
      description: "範囲の始まりの日 (YYYY-MM-DD)",
      example: "2026-12-11",
    }),
    to: z.iso.date().meta({
      description: `範囲の終わりの日 (YYYY-MM-DD、この日を含む)。from から ${DAYDUTY_DAYS_MAX} 日分まで。今日から ${DAYDUTY_DAYS_AHEAD_MAX} 日後より先は指定できない`,
      example: "2026-12-24",
    }),
  })
  .refine(({ from, to }) => from <= to, {
    path: ["to"],
    message: "to は from 以降の日付にしてください",
  })
  .refine(
    ({ from, to }) =>
      (Date.parse(to) - Date.parse(from)) / 86_400_000 < DAYDUTY_DAYS_MAX,
    {
      path: ["to"],
      message: `from から to までは ${DAYDUTY_DAYS_MAX} 日分までにしてください`,
    },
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
