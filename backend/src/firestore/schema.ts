import { Timestamp } from "firebase-admin/firestore";
import { z } from "zod";

import { type EventTime, dateOf } from "../utils/event_time.js";
import { countGraphemes } from "../utils/graphemes.js";
import { isDateRecurrence, isExpandable } from "../utils/schedule.js";
import { define, fieldMeta } from "./collection.js";

// const にして項目どうしで使い回さない。fieldMeta はスキーマ1つに説明を1つしか持てず、
// 後の項目の説明で上書きされる
const timestamp = () => z.instanceof(Timestamp);
const isoDate = () => z.iso.date();
const id = () => z.string().min(1);
const bytes = () => z.instanceof(Uint8Array);
const count = () => z.number().int().nonnegative();

const name = () =>
  z
    .string()
    .min(1)
    .refine((value) => countGraphemes(value) <= 50);

export const groups = define({
  path: "groups",
  description: "グループ (クラス)",
  id: id().register(fieldMeta, { description: "Firestore が振る ID" }),
  fields: z.object({
    name: name().register(fieldMeta, { description: "名前。50文字まで" }),
    classes_calendar_id: id().register(fieldMeta, {
      description: "授業を入れる Google カレンダーの ID",
    }),
    events_calendar_id: id().register(fieldMeta, {
      description: "行事を入れる Google カレンダーの ID",
    }),
    slack_event_channel_id: z.string().register(fieldMeta, {
      description: "行事を知らせる Slack のチャンネルの ID",
    }),
    weather_point: z
      .object({
        lat: z
          .number()
          .min(-90)
          .max(90)
          .register(fieldMeta, { description: "緯度" }),
        lon: z
          .number()
          .min(-180)
          .max(180)
          .register(fieldMeta, { description: "経度" }),
        municipality: z
          .object({
            code: z.string().length(6).register(fieldMeta, {
              description: "全国地方公共団体コード",
            }),
            prefecture: z.string().min(1).register(fieldMeta, {
              description: "都道府県名",
            }),
            name: z.string().min(1).register(fieldMeta, {
              description: "市区町村名",
            }),
          })
          .register(fieldMeta, {
            description: "地点の市区町村。lat・lon はその市区町村の点",
          }),
      })
      .register(fieldMeta, { description: "天気を取る地点" }),
    dayduty_notification_enabled: z.boolean().optional().register(fieldMeta, {
      description: "日直を Slack で知らせるか。無ければ知らせる",
    }),
    event_notification_enabled: z.boolean().optional().register(fieldMeta, {
      description: "当日のイベントを Slack で知らせるか。無ければ知らせる",
    }),
  }),
});

export const displays = define({
  path: "groups/{groupId}/displays",
  description: "グループに登録した教室のディスプレイ",
  id: id().register(fieldMeta, {
    description: "ディスプレイの匿名アカウントの uid",
  }),
  fields: z.object({
    name: name().register(fieldMeta, { description: "名前。50文字まで" }),
    created_at: timestamp().register(fieldMeta, {
      description: "登録した日時",
    }),
    removed_at: timestamp().optional().register(fieldMeta, {
      description:
        "匿名アカウントが消えて、登録が外れた日時。匿名アカウントの掃除が書く",
    }),
  }),
});

export const dayduty_days = define({
  path: "groups/{groupId}/dayduty_days",
  description: "日直の帳簿。確定した日ごとの日直",
  id: isoDate().register(fieldMeta, { description: "日付 (YYYY-MM-DD)" }),
  fields: z.object({
    date: isoDate().register(fieldMeta, {
      description: "日付 (YYYY-MM-DD)。ID と同じ",
    }),
    members: z
      .array(id())
      .register(fieldMeta, { description: "日直の名簿の ID" }),
    turns: z.record(id(), count()).register(fieldMeta, {
      description:
        "この日に使った番の数が変わった人の名簿の ID と、変わった後の値。最初に確定した日は全員の値",
    }),
    finalized_at: timestamp().register(fieldMeta, {
      description: "確定した日時",
    }),
  }),
});

export const dayduty_members = define({
  path: "groups/{groupId}/dayduty_members",
  description:
    "日直で各人が使った番の数の最新値。dayduty_days から作り直せる控え",
  id: id().register(fieldMeta, { description: "名簿の ID" }),
  fields: z.object({
    turns: count().register(fieldMeta, { description: "使った番の数" }),
  }),
});

export const dayduty_records = define({
  path: "groups/{groupId}/dayduty_records",
  description: "先生が日直に加えた操作。取り消しはドキュメントを消す",
  id: id().register(fieldMeta, { description: "Firestore が振る ID" }),
  fields: z.object({
    created_by: id().register(fieldMeta, {
      description: "操作した人の Firebase Auth の uid",
    }),
    created_at: timestamp().register(fieldMeta, {
      description: "操作した日時。変更は、この順に効かせる",
    }),
    ops: z
      .array(
        z.object({
          date: isoDate().register(fieldMeta, {
            description: "操作した日 (YYYY-MM-DD)",
          }),
          kind: z
            .literal("skip")
            .register(fieldMeta, { description: "飛ばす" }),
          member: id().register(fieldMeta, { description: "名簿の ID" }),
          turn: count().register(fieldMeta, {
            description: "その人の何回目の番を使ったことにするか",
          }),
        }),
      )
      .register(fieldMeta, { description: "操作" }),
  }),
});

// 予定の日付の形。Google Calendar API の Event と同じく、時刻のある予定は {dateTime} で区別する
const eventDate = () =>
  z.object({
    date: isoDate().register(fieldMeta, { description: "日付 (YYYY-MM-DD)" }),
  });

const recurrence = () => z.string().regex(/^RRULE:[^\r\n]+$/);

export const dayduty_rules = define({
  path: "groups/{groupId}/dayduty_rules",
  description:
    "日直の決まり。生徒を指せば、当てはまる日はその生徒を選ばない (生徒ごとの除外日)。指さなければ、当てはまる日は日直を置かず、誰の番も使わない (日直のない日)。日付と繰り返しは iCalendar (RFC 5545) と同じ意味",
  id: id().register(fieldMeta, { description: "Firestore が振る ID" }),
  fields: z
    .object({
      member: id().optional().register(fieldMeta, {
        description: "名簿の ID。無ければクラス全体",
      }),
      summary: z
        .string()
        .optional()
        .register(fieldMeta, { description: "名前 (SUMMARY)" }),
      start: eventDate().optional().register(fieldMeta, {
        description:
          "始まりの日 (DTSTART)。繰り返すときは最初の回の日で、なければいつからでも当たる",
      }),
      end: eventDate().optional().register(fieldMeta, {
        description:
          "終わりの日の翌日 (DTEND)。その日を含まない。繰り返すときは1回の終わり",
      }),
      recurrence: recurrence().optional().register(fieldMeta, {
        description: "繰り返し。RRULE の1行 (`RRULE:...`) で、終わりは UNTIL",
      }),
      enabled: z.boolean().register(fieldMeta, {
        description: "有効かどうか。false なら日直の計算に使わない",
      }),
    })
    .refine(({ start, end, recurrence }) =>
      recurrence ? !start === !end : Boolean(start && end),
    )
    .refine(({ start, end }) => !start || !end || start.date < end.date, {
      path: ["end"],
    })
    .refine(isExpandable, { path: ["recurrence"] }),
});

const eventTime = () =>
  z.union([
    eventDate(),
    z.object({
      dateTime: z
        .string()
        .regex(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\+09:00$/)
        .register(fieldMeta, {
          description: "日時。日本時間の ISO 8601 (YYYY-MM-DDTHH:mm:ss+09:00)",
        }),
    }),
  ]);

const eventContent = () => ({
  title: z.string().min(1).register(fieldMeta, { description: "名前" }),
  description: z
    .string()
    .optional()
    .register(fieldMeta, { description: "説明" }),
  location: z.string().optional().register(fieldMeta, { description: "場所" }),
  start: eventTime().register(fieldMeta, {
    description: "始まり。終日は {date}、時刻のあるイベントは {dateTime}",
  }),
  end: eventTime().register(fieldMeta, {
    description:
      "終わり。start と同じ種類で持つ。終日は終わりの日の翌日で、その日を含まない",
  }),
});

type EventTimes = { start: EventTime; end: EventTime };

const isEventPeriod = ({ start, end }: EventTimes) =>
  "date" in start
    ? "date" in end && start.date < end.date
    : "dateTime" in end && start.dateTime <= end.dateTime;

export const events = define({
  path: "groups/{groupId}/events",
  description:
    "イベント。繰り返すイベントは全部の回で1件。日付と繰り返しは iCalendar (RFC 5545) と同じ意味",
  id: z
    .string()
    .regex(/^[^_/]+$/)
    .register(fieldMeta, {
      description:
        "Firestore が振る ID。回の ID の区切りに使うので _ を含まない",
    }),
  fields: z
    .object({
      ...eventContent(),
      recurrence: recurrence().optional().register(fieldMeta, {
        description:
          "繰り返し。RRULE の1行 (`RRULE:...`)。終わりは UNTIL で、時刻のあるイベントでも日付 (その日を含む) で書く",
      }),
      overrides: z
        .array(
          z.union([
            z.object({
              date: isoDate().register(fieldMeta, {
                description: "繰り返しどおりなら始まる日 (YYYY-MM-DD)",
              }),
              cancelled: z.literal(true).register(fieldMeta, {
                description: "取りやめた回",
              }),
            }),
            z
              .object({
                date: isoDate().register(fieldMeta, {
                  description: "繰り返しどおりなら始まる日 (YYYY-MM-DD)",
                }),
                ...eventContent(),
              })
              .refine(isEventPeriod, { path: ["end"] }),
          ]),
        )
        .optional()
        .register(fieldMeta, {
          description:
            "その回だけ変えたか取りやめた回。繰り返しに当たる日を、1日に1件まで",
        }),
      ends_at: timestamp().register(fieldMeta, {
        description:
          "この日時より後にはどの回もない。期間で探すためのもので、終わりのない繰り返しは 9999-12-31",
      }),
    })
    .refine(isEventPeriod, { path: ["end"] })
    .refine(
      ({ start, recurrence }) =>
        !recurrence ||
        (isDateRecurrence(recurrence) &&
          isExpandable({ start: { date: dateOf(start) }, recurrence })),
      { path: ["recurrence"] },
    )
    .refine(({ recurrence, overrides }) => recurrence || !overrides, {
      path: ["overrides"],
    }),
});

export const notifications = define({
  path: "groups/{groupId}/notifications",
  description: "通知を今日送った記録。通知の種類ごとに1件",
  id: z
    .enum(["dayduty", "events"])
    .register(fieldMeta, { description: "通知の種類 (日直 / 行事)" }),
  fields: z.object({
    date: isoDate().register(fieldMeta, {
      description: "送った日 (YYYY-MM-DD)",
    }),
    sent: z.array(id()).optional().register(fieldMeta, {
      description: "日直の通知で、送った相手の名簿の ID",
    }),
  }),
});

const sendFailureReason = z.enum([
  "not_in_channel",
  "archived",
  "restricted",
  "cannot_dm",
  "unknown",
]);

/** 通知を送れなかった理由。画面で、利用者が直せるものだけ理由を書く */
export type SendFailureReason = z.infer<typeof sendFailureReason>;

export const notificationResults = define({
  path: "groups/{groupId}/notification_results",
  description:
    "通知を最後に送った結果。通知の種類ごとに1件。送った日の記録 (notifications) は送り直しのために消すので分ける",
  id: z
    .enum(["dayduty", "events"])
    .register(fieldMeta, { description: "通知の種類 (日直 / 行事)" }),
  fields: z.object({
    date: isoDate().register(fieldMeta, {
      description: "送った日 (YYYY-MM-DD)",
    }),
    failed: z.boolean().register(fieldMeta, {
      description: "送れなかった相手がいたか",
    }),
    reason: sendFailureReason.optional().register(fieldMeta, {
      description:
        "送れなかった理由。Slack の返したエラーから分ける。送れたときは無い",
    }),
    channel_id: id().optional().register(fieldMeta, {
      description: "行事の通知で、送った先の Slack のチャンネルの ID",
    }),
    failed_member_ids: z.array(id()).optional().register(fieldMeta, {
      description: "日直の通知で、送れなかった相手の名簿の ID",
    }),
  }),
});

const tokenProvider = z.literal("slack");

/** トークンを使うサービス */
export type TokenProvider = z.infer<typeof tokenProvider>;

export const tokens = define({
  path: "groups/{groupId}/tokens",
  description: "利用者が登録した外のサービスのトークン。暗号化して置く",
  id: tokenProvider.register(fieldMeta, {
    description: "トークンを使うサービス (slack)",
  }),
  fields: z.object({
    key_version: id().register(fieldMeta, {
      description: "暗号化に使った鍵の、Secret Manager のバージョン",
    }),
    iv: bytes().register(fieldMeta, {
      description: "AES-GCM の初期化ベクトル",
    }),
    ciphertext: bytes().register(fieldMeta, {
      description: "暗号化したトークン",
      secret: true,
    }),
    auth_tag: bytes().register(fieldMeta, {
      description: "AES-GCM の認証タグ",
    }),
    account: z.string().register(fieldMeta, {
      description:
        "トークンが属する、外のサービスのアカウントの ID (Slack ならワークスペースの ID)",
    }),
  }),
});

export const classmates = define({
  path: "classmates",
  description:
    "グループのメンバー。生徒と先生で持つ項目が違う。抜けた生徒も、帳簿や記録が ID で指すので行を残す",
  id: id().register(fieldMeta, {
    description: "Firestore が振る ID。古い行は <グループの ID>_<出席番号>",
  }),
  fields: z.union([
    z.object({
      group_id: id().register(fieldMeta, { description: "グループの ID" }),
      role: z.literal("student").register(fieldMeta, { description: "生徒" }),
      stuNo: z.number().int().positive().register(fieldMeta, {
        description: "出席番号。日直を回す順番で、1 から詰めて振る",
        pii: true,
      }),
      name: name().register(fieldMeta, {
        description: "名前。50文字まで",
        pii: true,
      }),
      joined_date: isoDate().optional().register(fieldMeta, {
        description: "入った日 (YYYY-MM-DD)。無ければ最初からいた",
      }),
    }),
    z.object({
      group_id: id().register(fieldMeta, { description: "グループの ID" }),
      role: z
        .literal("student")
        .register(fieldMeta, { description: "抜けた生徒" }),
      joined_date: isoDate().optional().register(fieldMeta, {
        description: "入った日 (YYYY-MM-DD)。無ければ最初からいた",
      }),
      left_date: isoDate().register(fieldMeta, {
        description:
          "抜けた日 (YYYY-MM-DD)。人を名指す値と出席番号は、抜けるときに消す",
      }),
    }),
    z.object({
      group_id: id().register(fieldMeta, { description: "グループの ID" }),
      role: z
        .literal("teacher")
        .register(fieldMeta, { description: "先生。日直の通知を受け取る" }),
      name: name().register(fieldMeta, {
        description: "名前。50文字まで",
        pii: true,
      }),
    }),
  ]),
});

export const member_links = define({
  path: "member_links",
  description:
    "メンバーと、外のサービスの人との結びつけ。メンバーはどのサービスかを知らず、サービスごとの連携が読み書きする",
  id: id().register(fieldMeta, {
    description:
      "サービスとメンバーの ID をつないだもの (<provider>_<member_id>)",
  }),
  fields: z.object({
    group_id: id().register(fieldMeta, { description: "グループの ID" }),
    member_id: id().register(fieldMeta, { description: "メンバーの ID" }),
    provider: z
      .literal("slack")
      .register(fieldMeta, { description: "外のサービス (slack)" }),
    external_id: id().register(fieldMeta, {
      description: "外のサービスがその人に付けた ID (Slack のメンバー ID)",
      pii: true,
    }),
  }),
});

export const role_bindings = define({
  path: "role_bindings",
  description: "権限の付与。誰に・どのロールを・どのリソースに",
  id: id().register(fieldMeta, {
    description:
      "subject・role・resource の SHA-256。手で入れた行はほかの ID のこともある",
  }),
  fields: z.object({
    subject: z
      .string()
      .regex(/^user:[^|]+$/)
      .register(fieldMeta, {
        description: "付与された相手。`user:<uid>` の形",
      }),
    role: id().register(fieldMeta, {
      description: "ロール名。authz/roles.ts にない名前は何も付与しない",
    }),
    resource: z
      .string()
      .regex(/^group:[^/|]+$/)
      .register(fieldMeta, {
        description: "付与したリソース。`group:<グループの ID>` の形",
      }),
    created_at: timestamp().register(fieldMeta, {
      description: "付与した日時",
    }),
  }),
});

export const display_pairings = define({
  path: "display_pairings",
  description: "ディスプレイを登録するために発行したコード",
  id: z
    .string()
    .regex(/^\d{6}$/)
    .register(fieldMeta, { description: "コード (6桁の数字)" }),
  fields: z.object({
    uid: id().register(fieldMeta, {
      description: "コードを発行したディスプレイの匿名アカウントの uid",
    }),
    expires_at: timestamp().register(fieldMeta, {
      description: "期限。過ぎた行は Firestore の TTL が消す",
    }),
  }),
});

export const display_pairing_failures = define({
  path: "display_pairing_failures",
  description: "ディスプレイの登録でコードを外した回数",
  id: id().register(fieldMeta, { description: "登録しようとした人の uid" }),
  fields: z.object({
    count: z
      .number()
      .int()
      .positive()
      .register(fieldMeta, { description: "外した回数" }),
    expires_at: timestamp().register(fieldMeta, {
      description: "数え直す日時。過ぎた行は Firestore の TTL が消す",
    }),
  }),
});

const googleAccount = () =>
  z.object({
    id: id().register(fieldMeta, {
      description: "Google アカウントの ID",
      pii: true,
    }),
    email: z.string().min(1).nullable().register(fieldMeta, {
      description:
        "Google アカウントのメールアドレス。差し替えた後のアカウントは、Google が確かめていないとき null",
      pii: true,
    }),
  });

export const google_account_swaps = define({
  path: "googleAccountSwaps",
  description:
    "連携する Google アカウントを差し替えている途中の控え。途中で止まったときに元のアカウントを付け直すため",
  id: id().register(fieldMeta, { description: "差し替えているユーザーの uid" }),
  fields: z.object({
    previous: googleAccount().register(fieldMeta, {
      description: "差し替える前のアカウント",
    }),
    next: googleAccount().register(fieldMeta, {
      description: "差し替えた後のアカウント",
    }),
    startedAt: timestamp().register(fieldMeta, {
      description: "差し替えを始めた日時",
    }),
  }),
});

export const migrations = define({
  path: "_migrations",
  description: "流したマイグレーション",
  id: z
    .string()
    .regex(/^\d{8}_[a-z0-9_]+$/)
    .register(fieldMeta, {
      description: "マイグレーションの名前 (ファイル名から拡張子を除いたもの)",
    }),
  fields: z.object({
    applied_at: timestamp().register(fieldMeta, { description: "流した日時" }),
    counts: z
      .record(z.string(), count())
      .register(fieldMeta, { description: "マイグレーションが返した件数" }),
  }),
});
