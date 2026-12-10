import { z } from "zod";

import { deprecated } from "../../openapi/deprecated.js";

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
            isMember: deprecated(
              z.boolean().meta({
                description:
                  "ボットがチャンネルに入っているか。画面は送り先を選ぶときに使わない",
              }),
            ),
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
