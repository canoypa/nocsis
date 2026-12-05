import { z } from "zod";

/**
 * Slack のメンバー ID。ワークスペースの人は U、Enterprise Grid の人は W で始まる
 */
const slackUserId = z
  .string()
  .regex(/^[UW][A-Z0-9]+$/, "Slack のメンバー ID (U か W で始まる英数字)")
  .max(32);

export const slackLinkSchema = z
  .object({
    memberId: z.string().meta({ description: "メンバーの ID" }),
    slackUserId: z.string().meta({ description: "Slack のメンバー ID" }),
  })
  .meta({
    $id: "SlackLink",
    description: "メンバーと Slack の人との結びつけ",
  });

export const slackLinksSchema = z
  .object({
    items: z.array(slackLinkSchema).meta({
      description: "今いるメンバー (生徒と先生) のうち、結びついている人だけ",
    }),
  })
  .meta({
    $id: "SlackLinks",
    description: "メンバーと Slack の人との結びつけ",
  });

export const slackLinkPutJsonSchema = z
  .object({
    slackUserId: slackUserId.meta({
      description: "結びつける Slack のメンバー ID",
    }),
  })
  .meta({
    $id: "SlackLinkPutJson",
    description: "メンバーに Slack の人を結びつけるのに使う JSON データ",
  });
