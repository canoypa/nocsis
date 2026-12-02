// TODO: 名簿 (classmates) はまだ定義していない。https://github.com/canoypa/nocsis/issues/1746
import { Timestamp } from "firebase-admin/firestore";
import { z } from "zod";

import { define, fieldMeta } from "./collection.js";

// const にして項目どうしで使い回さない。fieldMeta はスキーマ1つに説明を1つしか持てず、
// 後の項目の説明で上書きされる
const timestamp = () => z.instanceof(Timestamp);

export const groups = define({
  path: "groups",
  description: "グループ (クラス)",
  id: z.string().register(fieldMeta, { description: "Firestore が振る ID" }),
  fields: z.object({
    name: z.string().register(fieldMeta, { description: "名前" }),
    classes_calendar_id: z.string().register(fieldMeta, {
      description: "授業を入れる Google カレンダーの ID",
    }),
    events_calendar_id: z.string().register(fieldMeta, {
      description: "行事を入れる Google カレンダーの ID",
    }),
    slack_event_channel_id: z.string().register(fieldMeta, {
      description: "行事を知らせる Slack のチャンネルの ID",
    }),
    weather_point: z
      .object({
        lat: z.number().register(fieldMeta, { description: "緯度" }),
        lon: z.number().register(fieldMeta, { description: "経度" }),
      })
      .register(fieldMeta, { description: "天気を取る地点" }),
    dayduty_start_date: z.string().optional().register(fieldMeta, {
      description:
        "日直を数え始める日。ISO 8601 の日付か日時 (日時なら日本時間のその日)。ないグループは日直を使わない",
    }),
    dayduty_notification_enabled: z.boolean().optional().register(fieldMeta, {
      description: "日直を Slack で知らせるか。ないときは知らせる",
    }),
  }),
});

export const displays = define({
  path: "groups/{groupId}/displays",
  description: "グループに登録した教室のディスプレイ",
  id: z
    .string()
    .register(fieldMeta, { description: "ディスプレイの匿名アカウントの uid" }),
  fields: z.object({
    name: z.string().register(fieldMeta, { description: "名前" }),
    created_at: timestamp().register(fieldMeta, {
      description: "登録した日時",
    }),
    removed_at: timestamp().optional().register(fieldMeta, {
      description:
        "匿名アカウントが消えて、登録が外れた日時。functions の掃除が書く",
    }),
  }),
});

export const dayduty_days = define({
  path: "groups/{groupId}/dayduty_days",
  description: "日直の帳簿。確定した日ごとの日直",
  id: z.string().register(fieldMeta, { description: "日付 (YYYY-MM-DD)" }),
  fields: z.object({
    date: z
      .string()
      .register(fieldMeta, { description: "日付。ID と同じ (YYYY-MM-DD)" }),
    members: z
      .array(z.string())
      .register(fieldMeta, { description: "日直の名簿の ID" }),
    turns: z.record(z.string(), z.number()).register(fieldMeta, {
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
  id: z.string().register(fieldMeta, { description: "名簿の ID" }),
  fields: z.object({
    turns: z.number().register(fieldMeta, { description: "使った番の数" }),
  }),
});

export const dayduty_records = define({
  path: "groups/{groupId}/dayduty_records",
  description: "先生が日直に加えた操作。取り消しはドキュメントを消す",
  id: z.string().register(fieldMeta, { description: "Firestore が振る ID" }),
  fields: z.object({
    ops: z
      .array(
        z.object({
          date: z
            .string()
            .register(fieldMeta, { description: "操作した日 (YYYY-MM-DD)" }),
          kind: z
            .literal("skip")
            .register(fieldMeta, { description: "飛ばす" }),
          member: z.string().register(fieldMeta, { description: "名簿の ID" }),
          turn: z.number().register(fieldMeta, {
            description: "その人の何回目の番を使ったことにするか",
          }),
        }),
      )
      .optional()
      .register(fieldMeta, { description: "操作" }),
  }),
});

export const dayduty_rules = define({
  path: "groups/{groupId}/dayduty_rules",
  description: "日直の人ごとの決まり。当てはまる日はその人を選ばない",
  id: z.string().register(fieldMeta, { description: "Firestore が振る ID" }),
  fields: z.union([
    z.object({
      member: z.string().register(fieldMeta, { description: "名簿の ID" }),
      weekdays: z.array(z.number()).register(fieldMeta, {
        description: "選ばない曜日。ISO (月曜 1 〜 日曜 7)",
      }),
    }),
    z.object({
      member: z.string().register(fieldMeta, { description: "名簿の ID" }),
      from: z.string().register(fieldMeta, {
        description: "選ばない期間の初日 (YYYY-MM-DD)",
      }),
      to: z.string().register(fieldMeta, {
        description: "選ばない期間の最終日 (YYYY-MM-DD)",
      }),
    }),
  ]),
});

export const notifications = define({
  path: "groups/{groupId}/notifications",
  description: "通知を今日送った相手。通知の種類ごとに1件",
  id: z.string().register(fieldMeta, { description: "通知の種類 (dayduty)" }),
  fields: z.object({
    date: z
      .string()
      .register(fieldMeta, { description: "送った日 (YYYY-MM-DD)" }),
    sent: z
      .array(z.string())
      .register(fieldMeta, { description: "送った相手の名簿の ID" }),
  }),
});

export const role_bindings = define({
  path: "role_bindings",
  description: "権限の付与。誰に・どのロールを・どのリソースに",
  id: z.string().register(fieldMeta, {
    description:
      "subject・role・resource の SHA-256。手で入れた行はほかの ID のこともある",
  }),
  fields: z.object({
    subject: z.string().register(fieldMeta, {
      description: "付与された相手。`user:<uid>` の形",
    }),
    role: z.string().register(fieldMeta, {
      description: "ロール名。authz/roles.ts にない名前は何も付与しない",
    }),
    resource: z.string().register(fieldMeta, {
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
  id: z.string().register(fieldMeta, { description: "コード (6桁の数字)" }),
  fields: z.object({
    uid: z.string().register(fieldMeta, {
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
  id: z
    .string()
    .register(fieldMeta, { description: "登録しようとした人の uid" }),
  fields: z.object({
    count: z.number().register(fieldMeta, { description: "外した回数" }),
    expires_at: timestamp().register(fieldMeta, {
      description: "数え直す日時。過ぎた行は Firestore の TTL が消す",
    }),
  }),
});

const googleAccount = () =>
  z.object({
    id: z.string().register(fieldMeta, {
      description: "Google アカウントの ID",
      pii: true,
    }),
    email: z.string().nullable().register(fieldMeta, {
      description: "Google アカウントのメールアドレス",
      pii: true,
    }),
  });

export const google_account_swaps = define({
  path: "googleAccountSwaps",
  description:
    "連携する Google アカウントを差し替えている途中の控え。途中で止まったときに元のアカウントを付け直すため",
  id: z
    .string()
    .register(fieldMeta, { description: "差し替えているユーザーの uid" }),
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
  id: z.string().register(fieldMeta, {
    description: "マイグレーションの名前 (ファイル名から拡張子を除いたもの)",
  }),
  fields: z.object({
    applied_at: timestamp().register(fieldMeta, { description: "流した日時" }),
    counts: z
      .record(z.string(), z.number())
      .register(fieldMeta, { description: "マイグレーションが返した件数" }),
  }),
});
