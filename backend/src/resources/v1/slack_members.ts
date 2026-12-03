import { z } from "zod";

export const slackMembersSchema = z
  .object({
    listable: z.boolean().meta({
      description:
        "一覧を読めたか。Slack のアプリにメンバーを読む権限 (users:read) が無ければ false で、items は空",
    }),
    items: z
      .array(
        z
          .object({
            slackUserId: z
              .string()
              .meta({ description: "Slack のメンバー ID" }),
            displayName: z.string().meta({
              description:
                "Slack が画面に出す名前。表示名があれば表示名、無ければ氏名。どちらも無ければ空",
            }),
            realName: z.string().meta({ description: "氏名。無ければ空" }),
            image: z.url().optional().meta({
              description: "プロフィール画像 (72px) の URL",
            }),
          })
          .meta({
            $id: "SlackMember",
            description: "Slack のワークスペースの1人",
          }),
      )
      .meta({ description: "Slack が返す順" }),
  })
  .meta({
    $id: "SlackMembers",
    description:
      "グループが連携している Slack のワークスペースで、通知を受け取れる人。無効にした人とボットは含めない",
  });
