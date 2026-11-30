// Firestore に置くデータの定義。コレクションと項目の一覧はこのファイルで見る。
//
// clients/collections.ts の collection() で、この定義から型の付いた参照を作る。
// その参照に項目を直接書くと、定義にない項目は型エラーになる。
//
// TODO: 名簿 (classmates) はまだ定義していない。https://github.com/canoypa/nocsis/issues/1746
import { type DocumentData, Timestamp } from "firebase-admin/firestore";
import { z } from "zod";

declare module "zod/v4/core" {
  interface GlobalMeta {
    /**
     * 個人情報。人を名指す値 (名前・連絡先・学校や外部のサービスが付けた番号や ID)。
     * nocsis が振った ID (Firebase Auth の uid、名簿の ID) は含めない
     */
    pii?: true;
  }
}

export type CollectionDef<
  Path extends string = string,
  Fields extends z.ZodType<DocumentData> = z.ZodType<DocumentData>,
> = {
  /** コレクションのパス。`{名前}` は親のドキュメントの ID */
  path: Path;
  description: string;
  /** ドキュメント ID に何を使うか */
  id: string;
  fields: Fields;
};

/** コレクションのドキュメントの型 */
export type Doc<Def extends CollectionDef> = z.infer<Def["fields"]>;

const define = <Path extends string, Fields extends z.ZodType<DocumentData>>(
  def: CollectionDef<Path, Fields>,
) => def;

const timestamp = z.instanceof(Timestamp);
const isoDate = z.string().meta({ description: "YYYY-MM-DD" });

export const groups = define({
  path: "groups",
  description: "グループ (クラス)",
  id: "自動",
  fields: z.object({
    name: z.string().meta({ description: "名前" }),
    classes_calendar_id: z
      .string()
      .meta({ description: "授業を入れる Google カレンダーの ID" }),
    events_calendar_id: z
      .string()
      .meta({ description: "行事を入れる Google カレンダーの ID" }),
    slack_event_channel_id: z
      .string()
      .meta({ description: "行事を知らせる Slack のチャンネルの ID" }),
    weather_point: z
      .object({
        lat: z.number().meta({ description: "緯度" }),
        lon: z.number().meta({ description: "経度" }),
      })
      .meta({ description: "天気を取る地点" }),
    dayduty_start_date: z.string().optional().meta({
      description:
        "日直を数え始める日。ISO 8601 の日付か日時 (日時なら日本時間のその日)。ないグループは日直を使わない",
    }),
    dayduty_notification_enabled: z
      .boolean()
      .optional()
      .meta({ description: "日直を Slack で知らせるか。ないときは知らせる" }),
  }),
});

export const displays = define({
  path: "groups/{groupId}/displays",
  description: "グループに登録した教室のディスプレイ",
  id: "ディスプレイの匿名アカウントの uid",
  fields: z.object({
    name: z.string().meta({ description: "名前" }),
    created_at: timestamp.meta({ description: "登録した日時" }),
    removed_at: timestamp.optional().meta({
      description:
        "匿名アカウントが消えて、登録が外れた日時。functions の掃除が書く",
    }),
  }),
});

export const dayduty_days = define({
  path: "groups/{groupId}/dayduty_days",
  description: "日直の帳簿。確定した日ごとの日直",
  id: "日付 (YYYY-MM-DD)",
  fields: z.object({
    date: isoDate.meta({ description: "日付。ID と同じ" }),
    members: z.array(z.string()).meta({ description: "日直の名簿の ID" }),
    turns: z.record(z.string(), z.number()).meta({
      description:
        "この日に使った番の数が変わった人の名簿の ID と、変わった後の値",
    }),
    finalized_at: timestamp.meta({ description: "確定した日時" }),
  }),
});

export const dayduty_members = define({
  path: "groups/{groupId}/dayduty_members",
  description:
    "日直で各人が使った番の数の最新値。dayduty_days から作り直せる控え",
  id: "名簿の ID",
  fields: z.object({
    turns: z.number().meta({ description: "使った番の数" }),
  }),
});

export const dayduty_records = define({
  path: "groups/{groupId}/dayduty_records",
  description: "先生が日直に加えた操作。取り消しはドキュメントを消す",
  id: "自動",
  fields: z.object({
    ops: z
      .array(
        z.object({
          date: isoDate.meta({ description: "操作した日" }),
          kind: z.literal("skip").meta({ description: "飛ばす" }),
          member: z.string().meta({ description: "名簿の ID" }),
          turn: z
            .number()
            .meta({ description: "その人の何回目の番を使ったことにするか" }),
        }),
      )
      .optional()
      .meta({ description: "操作" }),
  }),
});

export const dayduty_rules = define({
  path: "groups/{groupId}/dayduty_rules",
  description: "日直の人ごとの決まり。当てはまる日はその人を選ばない",
  id: "自動",
  fields: z.union([
    z.object({
      member: z.string().meta({ description: "名簿の ID" }),
      weekdays: z
        .array(z.number())
        .meta({ description: "選ばない曜日。ISO (月曜 1 〜 日曜 7)" }),
    }),
    z.object({
      member: z.string().meta({ description: "名簿の ID" }),
      from: isoDate.meta({ description: "選ばない期間の初日" }),
      to: isoDate.meta({ description: "選ばない期間の最終日" }),
    }),
  ]),
});

export const notifications = define({
  path: "groups/{groupId}/notifications",
  description: "通知を今日送った相手。通知の種類ごとに1件",
  id: "通知の種類 (dayduty)",
  fields: z.object({
    date: isoDate.meta({ description: "送った日" }),
    sent: z.array(z.string()).meta({ description: "送った相手の名簿の ID" }),
  }),
});

export const role_bindings = define({
  path: "role_bindings",
  description: "権限の付与。誰に・どのロールを・どのリソースに",
  id: "subject・role・resource の SHA-256",
  fields: z.object({
    subject: z
      .string()
      .meta({ description: "付与された相手。`user:<uid>` の形" }),
    role: z.string().meta({
      description: "ロール名。authz/roles.ts にない名前は何も付与しない",
    }),
    resource: z
      .string()
      .meta({ description: "付与したリソース。`group:<グループの ID>` の形" }),
    created_at: timestamp.meta({ description: "付与した日時" }),
  }),
});

export const display_pairings = define({
  path: "display_pairings",
  description: "ディスプレイを登録するために発行したコード",
  id: "コード (6桁の数字)",
  fields: z.object({
    uid: z.string().meta({
      description: "コードを発行したディスプレイの匿名アカウントの uid",
    }),
    expires_at: timestamp.meta({
      description: "期限。過ぎた行は Firestore の TTL が消す",
    }),
  }),
});

export const display_pairing_failures = define({
  path: "display_pairing_failures",
  description: "ディスプレイの登録でコードを外した回数",
  id: "登録しようとした人の uid",
  fields: z.object({
    count: z.number().meta({ description: "外した回数" }),
    expires_at: timestamp.meta({
      description: "数え直す日時。過ぎた行は Firestore の TTL が消す",
    }),
  }),
});

const googleAccount = z.object({
  id: z.string().meta({ description: "Google アカウントの ID", pii: true }),
  email: z
    .string()
    .nullable()
    .meta({ description: "Google アカウントのメールアドレス", pii: true }),
});

export const google_account_swaps = define({
  path: "googleAccountSwaps",
  description:
    "連携する Google アカウントを差し替えている途中の控え。途中で止まったときに元のアカウントを付け直すため",
  id: "差し替えているユーザーの uid",
  fields: z.object({
    previous: googleAccount.meta({ description: "差し替える前のアカウント" }),
    next: googleAccount.meta({ description: "差し替えた後のアカウント" }),
    startedAt: timestamp.meta({ description: "差し替えを始めた日時" }),
  }),
});

export const migrations = define({
  path: "_migrations",
  description: "流したマイグレーション",
  id: "マイグレーションの名前 (ファイル名から拡張子を除いたもの)",
  fields: z.object({
    applied_at: timestamp.meta({ description: "流した日時" }),
    counts: z
      .record(z.string(), z.number())
      .meta({ description: "マイグレーションが返した件数" }),
  }),
});
