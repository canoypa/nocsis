import { z } from "zod";

export const slackTokenCheckSchema = z
  .object({
    authenticated: z.boolean().meta({
      description:
        "Slack がトークンを受け付けたか。false なら workspace・botName・scopes は無い",
    }),
    workspace: z
      .object({
        id: z.string().meta({ description: "ワークスペースの ID" }),
        name: z.string().meta({ description: "ワークスペースの名前" }),
        url: z.string().meta({ description: "ワークスペースの URL" }),
        icon: z.url().optional().meta({
          description:
            "ワークスペースのアイコン (68px) の URL。team:read が無ければ無い",
        }),
      })
      .optional()
      .meta({ description: "トークンの Slack app を入れたワークスペース" }),
    botName: z
      .string()
      .optional()
      .meta({ description: "トークンのボットのユーザー名" }),
    scopes: z
      .object({
        chatWrite: z.boolean().meta({
          description: "chat:write。通知を送るのに要る",
        }),
        chatWriteCustomize: z.boolean().meta({
          description:
            "chat:write.customize。通知の送り主の名前とアイコンを変えるのに使う",
        }),
        usersRead: z.boolean().meta({
          description: "users:read。メンバーに結びつける人を一覧するのに使う",
        }),
        channelsRead: z.boolean().meta({
          description: "channels:read。送り先のチャンネルを一覧するのに使う",
        }),
        teamRead: z.boolean().meta({
          description: "team:read。ワークスペースのアイコンを読むのに使う",
        }),
      })
      .optional()
      .meta({ description: "Nocsis が使う権限のそれぞれを持つか" }),
  })
  .meta({
    $id: "SlackTokenCheck",
    description: "Slack のボットトークンを Slack に問い合わせた結果",
  });

export const slackIntegrationSchema = z
  .object({
    registered: z.boolean().meta({ description: "トークンを登録しているか" }),
    check: slackTokenCheckSchema.optional().meta({
      description: "登録しているトークンを、今 Slack に問い合わせた結果",
    }),
  })
  .meta({
    $id: "SlackIntegration",
    description:
      "グループの Slack 連携。通知に使うボットトークンを登録しているか",
  });

export const slackBotTokenJsonSchema = z
  .object({
    token: z
      .string()
      .trim()
      .max(256)
      // ユーザートークン (xoxp-) では、ボットでなく人として投稿してしまう
      .regex(/^xoxb-[\w-]+$/, "Slack のボットトークン (xoxb-) ではありません")
      .meta({ description: "Slack のボットトークン (xoxb-)" }),
  })
  .meta({
    $id: "SlackBotTokenJson",
    description:
      "Slack のボットトークンを確かめる・登録するのに使う JSON データ",
  });
