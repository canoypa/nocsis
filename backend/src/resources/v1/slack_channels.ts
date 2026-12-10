import { z } from "zod";

export const slackChannelsSchema = z
  .object({
    listable: z.boolean().meta({
      description:
        "一覧を読めたか。Slack のアプリにチャンネルを読む権限 (channels:read) が無ければ false で、items は空",
    }),
    items: z
      .array(
        z
          .object({
            id: z.string().meta({ description: "チャンネルの ID" }),
            name: z
              .string()
              .meta({ description: "チャンネルの名前 (# を除く)" }),
            isMember: z.boolean().meta({
              description:
                "ボットがチャンネルに入っているか。入っていないチャンネルには、chat:write だけでは送れない",
            }),
          })
          .meta({
            $id: "SlackChannel",
            description: "Slack のワークスペースの公開チャンネル",
          }),
      )
      .meta({ description: "Slack が返す順" }),
  })
  .meta({
    $id: "SlackChannels",
    description:
      "グループが連携している Slack のワークスペースの公開チャンネル。アーカイブしたものは含めない",
  });
