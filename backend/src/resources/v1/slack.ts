import { z } from "zod";

/**
 * Slack のメンバー ID。ワークスペースの人は U、Enterprise Grid の人は W で始まる
 */
const slackUserId = z
  .string()
  .regex(/^[UW][A-Z0-9]+$/, "Slack のメンバー ID (U か W で始まる英数字)")
  .max(32);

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

export const slackLinkSchema = z
  .object({
    memberId: z.string().meta({ description: "名簿の生徒の ID" }),
    slackUserId: z.string().meta({ description: "Slack のメンバー ID" }),
  })
  .meta({
    $id: "SlackLink",
    description: "名簿の生徒と Slack の人との結びつけ",
  });

export const slackLinksSchema = z
  .object({
    items: z.array(slackLinkSchema).meta({
      description: "今いる生徒のうち、結びついている人だけ",
    }),
  })
  .meta({
    $id: "SlackLinks",
    description: "名簿の生徒と Slack の人との結びつけ",
  });

export const slackLinkPutJsonSchema = z
  .object({
    slackUserId: slackUserId.meta({
      description: "結びつける Slack のメンバー ID",
    }),
  })
  .meta({
    $id: "SlackLinkPutJson",
    description: "生徒に Slack の人を結びつけるのに使う JSON データ",
  });
