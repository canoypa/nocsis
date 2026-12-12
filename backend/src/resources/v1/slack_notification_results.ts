import { z } from "zod";

const reason = z
  .enum(["not_in_channel", "archived", "restricted", "cannot_dm", "unknown"])
  .meta({
    $id: "SlackSendFailureReason",
    description:
      "送れなかった理由。not_in_channel: Slack app がチャンネルに入っていない、archived: チャンネルがアーカイブされている、restricted: チャンネルに投稿できる人が限られている、cannot_dm: DM を送れない、unknown: それ以外",
  });

const date = z.iso.date().meta({ description: "送った日 (YYYY-MM-DD)" });

export const slackNotificationResultsSchema = z
  .object({
    dayduty: z
      .object({
        date,
        failed: z.boolean().meta({ description: "送れなかった相手がいたか" }),
        reason: reason.optional().meta({
          description: "送れなかった理由。相手ごとに違えば unknown",
        }),
        failedMembers: z
          .array(
            z.object({
              id: z.string().meta({ description: "メンバーの ID" }),
              name: z.string().nullable().meta({
                description: "名前。抜けたか消したメンバーは null",
              }),
            }),
          )
          .meta({ description: "送れなかった相手。送れたときは空" }),
      })
      .optional()
      .meta({ description: "日直の通知。まだ送っていなければ無い" }),
    events: z
      .object({
        date,
        failed: z.boolean().meta({ description: "送れなかったか" }),
        reason: reason.optional(),
        channelId: z
          .string()
          .meta({ description: "送った先の Slack のチャンネルの ID" }),
      })
      .optional()
      .meta({ description: "イベントの通知。まだ送っていなければ無い" }),
  })
  .meta({
    $id: "SlackNotificationResults",
    description:
      "Slack の通知を最後に送った結果。通知の種類ごとに最新の1回だけ。トークンを替えるか登録を解除すると消える",
  });
