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
          editable: z.boolean().meta({
            description:
              "先生が日直を変えられる日か。今日より前と確定した日は変えられない",
          }),
          members: z
            .array(
              z.object({
                id: z.string().meta({ description: "生徒の ID" }),
                name: z.string().meta({ description: "名前" }),
                next_date_if_skipped: z.iso
                  .date()
                  .nullable()
                  .optional()
                  .meta({
                    description: `この日の番を飛ばしたときに、次に務める日 (YYYY-MM-DD)。変えられない日 (今日より前と確定した日) には無い。今日から ${DAYDUTY_DAYS_AHEAD_MAX} 日後までに来なければ null`,
                  }),
              }),
            )
            .meta({ description: "その日の日直。いない日は空" }),
          change: z
            .object({
              id: z.string().meta({
                description: "変更の記録の ID。取り消すときに使う",
              }),
              previous_members: z
                .array(
                  z.object({
                    id: z.string().meta({ description: "生徒の ID" }),
                    name: z.string().meta({ description: "名前" }),
                  }),
                )
                .meta({
                  description: "この変更を取り消したときの、その日の日直",
                }),
            })
            .optional()
            .meta({
              description:
                "この日に先生が加えた変更のうち、最後のもの。変えられない日と、後から同じ日かそれより先の日に変更を加えて取り消せないときは無い",
            }),
        }),
      )
      .meta({ description: "最初の日から最後の日まで、1日ずつ" }),
  })
  .meta({
    $id: "DaydutyDays",
    description: "日付の範囲の日直",
  });

export const daydutyRecordCreateJsonSchema = z
  .object({
    kind: z.literal("skip").meta({ description: "飛ばす" }),
    date: z.iso.date().meta({
      description: "変える日 (YYYY-MM-DD)。今日から、確定していない日まで",
      example: "2026-12-14",
    }),
    member: z.string().min(1).meta({
      description: "その日の日直の、生徒の ID",
    }),
  })
  .meta({ description: "日直に加える変更" });

export const daydutyRecordSchema = z
  .object({
    id: z.string().meta({ description: "変更の記録の ID" }),
  })
  .meta({ $id: "DaydutyRecord", description: "日直に加えた変更" });
