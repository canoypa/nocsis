import { z } from "zod";

import { instantOf, toEventTime } from "../../utils/event_time.js";
import { countGraphemes } from "../../utils/graphemes.js";
import { isDateRecurrence, untilOf } from "../../utils/schedule.js";

const eventTimeSchema = z
  .object({
    date: z
      .string()
      .date()
      .optional()
      .meta({ description: "終日の予定の日付" }),
    dateTime: z
      .string()
      .datetime({ offset: true })
      .optional()
      .meta({ description: "時刻のある予定の日時" }),
  })
  .refine(
    (time) => (time.date === undefined) !== (time.dateTime === undefined),
    { message: "date と dateTime のどちらか一方だけが必要です" },
  )
  .meta({
    $id: "EventTime",
    description: "イベントの日付か日時。どちらか一方だけが入る",
  });

export const eventSchema = z
  .object({
    id: z.string().meta({ description: "ID" }),
    startAt: z
      .union([z.string().date(), z.string().datetime({ offset: true })])
      .meta({ description: "開始日時" }),
    endAt: z
      .union([z.string().date(), z.string().datetime({ offset: true })])
      .meta({ description: "終了日時" }),
    start: eventTimeSchema,
    end: eventTimeSchema.meta({
      description: "終了。終日の予定は翌日の日付で、その日を含まない",
    }),
    title: z.string().meta({ description: "タイトル" }),
    description: z.string().optional().meta({ description: "説明" }),
    location: z.string().optional().meta({ description: "場所" }),
    isAllDay: z.boolean().meta({ description: "終日イベントかどうか" }),
    recurrence: z.string().optional().meta({
      description:
        "繰り返し (RFC 5545 の RRULE の1行)。繰り返すイベントの1回のときだけ入る",
    }),
  })
  .meta({
    $id: "Event",
    description: "イベント",
  });

// 昔の日本時間は +09:00 と違う時差になり、保存できない。打ち間違えた年もここで断る
const YEARS = { min: 2000, max: 2099 };

const isInYears = (year: number): boolean =>
  YEARS.min <= year && year <= YEARS.max;

// 応答と同じ $id にすると、書き出しで応答のモデルの名前が変わる
const eventTimeInputSchema = eventTimeSchema.meta({
  $id: "EventTimeInput",
  description: "イベントの日付か日時。どちらか一方だけを入れる",
});

export const eventInputSchema = z
  .object({
    title: z
      .string()
      .min(1)
      .refine((value) => countGraphemes(value) <= 50, {
        message: "50文字までにしてください",
      })
      .meta({ description: "名前。50文字まで", example: "テスト保護者会" }),
    description: z
      .string()
      .min(1)
      .max(8192)
      .optional()
      .meta({ description: "説明" }),
    location: z
      .string()
      .min(1)
      .max(1024)
      .optional()
      .meta({ description: "場所" }),
    start: eventTimeInputSchema.meta({
      description:
        "始まり。繰り返しに当たらない日なら、その後の最初の回から始める",
    }),
    end: eventTimeInputSchema.meta({
      description:
        "終わり。start と同じ種類で入れる。終日のイベントは翌日の日付で、その日を含まない",
    }),
    recurrence: z
      .string()
      .regex(/^RRULE:[^\r\n]+$/)
      .optional()
      .meta({
        description:
          "繰り返し (RFC 5545 の RRULE の1行)。日・週・月・年の単位で、終わりは UNTIL。時刻のあるイベントでも、UNTIL は日付 (その日を含む) で書く",
        example: "RRULE:FREQ=MONTHLY;BYDAY=3WE;UNTIL=20270319",
      }),
  })
  .refine(
    ({ start, end }) => (start.date === undefined) === (end.date === undefined),
    { path: ["end"], message: "start と end は、同じ種類にしてください" },
  )
  .refine(
    ({ start, end }) =>
      instantOf(toEventTime(start)) < instantOf(toEventTime(end)),
    { path: ["end"], message: "end は start より後にしてください" },
  )
  .refine(
    ({ start, end }) =>
      [start, end].every((time) =>
        isInYears(instantOf(toEventTime(time)).year),
      ),
    {
      path: ["start"],
      message: `${YEARS.min}年から${YEARS.max}年までにしてください`,
    },
  )
  .refine(
    ({ recurrence }) => {
      if (recurrence === undefined) return true;
      if (!isDateRecurrence(recurrence)) return false;
      const until = untilOf(recurrence);
      return until === undefined || isInYears(Number(until.slice(0, 4)));
    },
    {
      path: ["recurrence"],
      message: "日単位の繰り返しにし、終わりは日付の UNTIL にしてください",
    },
  )
  .meta({
    $id: "EventInput",
    description:
      "イベントの追加と変更に使う JSON データ。日付と繰り返しは iCalendar (RFC 5545) と同じ意味",
  });
