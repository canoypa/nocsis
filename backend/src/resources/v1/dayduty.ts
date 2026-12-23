import { z } from "zod";

import { countGraphemes } from "../../utils/graphemes.js";
import { isExpandable } from "../../utils/schedule.js";

export const daydutyQuerySchema = z.object({
  date: z.string().datetime({ offset: true }).optional().meta({
    description: "日直を取得する日付（ISO形式、省略時は今日）",
    example: "2024-01-01T00:00:00+09:00",
  }),
});

export const daydutyResponseSchema = z
  .object({
    name: z
      .string()
      .meta({ description: "1人目の名前。日直のいない日は空の文字列" }),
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

const memberSchema = () =>
  z.object({
    id: z.string().meta({ description: "生徒の ID" }),
    name: z.string().meta({ description: "名前" }),
  });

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
                if_skipped: memberSchema().optional().meta({
                  description:
                    "この日のこの人の番をスキップしたときの、この日の日直。ほかにいなければ同じ人の次の番が務める。変えられない日には無い",
                }),
                if_unavailable: memberSchema().optional().meta({
                  description:
                    "この日をこの人の日直をしない日にしたときの、この日の日直。変えられない日と、ほかに務める人がいないときは無い",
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
          events: z
            .array(
              z.object({
                kind: z
                  .enum(["add", "skip", "swap", "unavailable", "no_duty"])
                  .meta({
                    description:
                      "add: 日直のない日に日直を置いた。skip: 番をスキップした。swap: 2人の順番を入れ替えた。unavailable: その人の日直をしない日に番が来た。no_duty: 日直のない日",
                  }),
                members: z.array(memberSchema()).meta({
                  description:
                    "skip と unavailable はその人、swap は入れ替えた2人 (順番の順)。ほかは空",
                }),
                result: memberSchema().optional().meta({
                  description:
                    "これを受けて番が回った人。最後の出来事ではその日の日直。no_duty と、回る人がいないときは無い",
                }),
                rule: z
                  .object({
                    id: z.string().meta({ description: "日直の決まりの ID" }),
                    summary: z
                      .string()
                      .optional()
                      .meta({ description: "決まりの名前" }),
                  })
                  .optional()
                  .meta({
                    description:
                      "unavailable と no_duty の、当てはまった決まり",
                  }),
                record_id: z.string().optional().meta({
                  description:
                    "add、skip、swap の、取り消せる変更の記録の ID。過ぎた日にもう効いた変更には無い",
                }),
              }),
            )
            .meta({
              description:
                "その日に起きたことを、番が来た順に。日直のない日は no_duty が先頭。前の日の変更で番がずれただけのときは何も入らない",
            }),
          if_added: memberSchema().optional().meta({
            description:
              "日直のない日に日直を置いたときの日直。変えられる、まだ日直を置いていない日直のない日で、務める人がいるときだけ",
          }),
        }),
      )
      .meta({ description: "最初の日から最後の日まで、1日ずつ" }),
  })
  .meta({
    $id: "DaydutyDays",
    description: "日付の範囲の日直",
  });

const recordDate = () =>
  z.iso.date().meta({
    description: "変える日 (YYYY-MM-DD)。今日から、確定していない日まで",
    example: "2026-12-14",
  });

const recordMember = () =>
  z.string().min(1).meta({ description: "その日の日直の、生徒の ID" });

export const daydutySkipCreateJsonSchema = z
  .object({ date: recordDate(), member: recordMember() })
  .meta({
    $id: "DaydutySkipCreateJson",
    description: "日直の今回の番をスキップするのに使う JSON データ",
  });

export const daydutySwapCreateJsonSchema = z
  .object({
    date: recordDate(),
    member: recordMember(),
    partner: z
      .object({
        date: z.iso.date().meta({
          description:
            "入れ替える相手の日 (YYYY-MM-DD)。date と別の、変えられる日",
          example: "2026-12-16",
        }),
        member: recordMember(),
      })
      .meta({ description: "入れ替える相手" }),
  })
  .refine(({ member, partner }) => member !== partner.member, {
    path: ["partner", "member"],
    message: "同じ人どうしは入れ替えられません",
  })
  .meta({
    $id: "DaydutySwapCreateJson",
    description: "2つの日の日直の順番を入れ替えるのに使う JSON データ",
  });

export const daydutyAdditionCreateJsonSchema = z
  .object({ date: recordDate() })
  .meta({
    $id: "DaydutyAdditionCreateJson",
    description: "日直のない日に日直を置くのに使う JSON データ",
  });

export const daydutyRecordSchema = z
  .object({
    id: z.string().meta({ description: "変更の記録の ID" }),
  })
  .meta({ $id: "DaydutyRecord", description: "日直に加えた変更" });

const ruleDate = () =>
  z.object({
    date: z.iso.date().meta({ description: "日付 (YYYY-MM-DD)" }),
  });

const ruleFields = {
  summary: z
    .string()
    .min(1)
    .refine((value) => countGraphemes(value) <= 50, {
      message: "50文字までにしてください",
    })
    .optional()
    .meta({
      description: "名前 (iCalendar の SUMMARY)。50文字まで",
      example: "冬休み",
    }),
  start: ruleDate().optional().meta({
    description:
      "始まりの日 (DTSTART)。繰り返すときは最初の回の日で、なければいつからでも当たる",
  }),
  end: ruleDate().optional().meta({
    description:
      "終わりの日の翌日 (DTEND)。その日を含まない。start と組で付ける。繰り返すときは1回の終わり",
  }),
  recurrence: z
    .string()
    .regex(/^RRULE:[^\r\n]+$/)
    .optional()
    .meta({
      description:
        "繰り返し (RFC 5545 の RRULE の1行)。日・週・月・年の単位で、終わりは UNTIL",
      example: "RRULE:FREQ=WEEKLY;BYDAY=WE",
    }),
};

export const daydutyRuleJsonSchema = z
  .object({
    member: z.string().min(1).optional().meta({
      description:
        "選ばない生徒の ID。無ければクラス全体で、当てはまる日は日直を置かず、誰の番も使わない",
    }),
    ...ruleFields,
  })
  .refine(
    ({ start, end, recurrence }) =>
      recurrence ? !start === !end : Boolean(start && end),
    {
      path: ["start"],
      message:
        "繰り返さないときは start と end を、繰り返すときは両方か、どちらも付けないでください",
    },
  )
  .refine(({ start, end }) => !start || !end || start.date < end.date, {
    path: ["end"],
    message: "end は start より後の日にしてください",
  })
  .refine(isExpandable, {
    path: ["recurrence"],
    message:
      "日単位で展開できる繰り返しにし、start があるときは start を最初の回にしてください",
  })
  .meta({
    $id: "DaydutyRuleInput",
    description:
      "日直の決まり。生徒を指せば生徒ごとの除外日、指さなければ日直のない日。日付と繰り返しは iCalendar (RFC 5545) と同じ意味",
  });

export const daydutyRuleSchema = z
  .object({
    id: z.string().meta({ description: "日直の決まりの ID" }),
    member: z
      .object({
        id: z.string().meta({ description: "生徒の ID" }),
        name: z.string().meta({ description: "名前" }),
      })
      .optional()
      .meta({ description: "選ばない生徒。無ければクラス全体 (日直のない日)" }),
    ...ruleFields,
  })
  .meta({
    $id: "DaydutyRule",
    description: "日直の決まり (生徒ごとの除外日か、日直のない日)",
  });

export const daydutyRulesSchema = z
  .object({
    items: z.array(daydutyRuleSchema).meta({
      description:
        "日直のない日と、今いる生徒の除外日。日直のない日が先で、除外日は出席番号の順。同じ生徒の中は始まりの順",
    }),
  })
  .meta({ $id: "DaydutyRules", description: "日直の決まりの一覧" });
