import { Hono } from "hono";
import { describeRoute, resolver, validator } from "hono-openapi";
import { z } from "zod";

import { firestore } from "../../clients/firebase.js";
import { authentication } from "../../middlewares/authenticate.js";
import {
  type AuthorizedEnv,
  authorize,
  groupOf,
} from "../../middlewares/authorize.js";
import { groupExists } from "../../middlewares/group_exists.js";
import { slackNotificationResultsSchema } from "../../resources/v1/slack_notification_results.js";
import { notificationResultsOf } from "../../services/notification_result_service.js";

/** グループの Slack の通知を送った結果 */
export const slackNotificationResultsRoutes = new Hono<AuthorizedEnv>();

const groupParamSchema = z.object({
  groupId: z.string().meta({ description: "グループのID" }),
});

type Results = z.infer<typeof slackNotificationResultsSchema>;

/** メンバーの名前。抜けた生徒は名前を消してあり、消したメンバーは行が無い */
const namesOf = async (groupId: string, memberIds: readonly string[]) => {
  if (memberIds.length === 0) return new Map<string, string>();
  const docs = await firestore.getAll(
    ...memberIds.map((id) => firestore.collection("classmates").doc(id)),
  );
  return new Map(
    docs
      .filter(
        (doc) =>
          doc.get("group_id") === groupId &&
          typeof doc.get("name") === "string",
      )
      .map((doc) => [doc.id, doc.get("name") as string]),
  );
};

slackNotificationResultsRoutes.get(
  "/:groupId/slack/notification-results",
  describeRoute({
    description:
      "グループの Slack の通知 (日直、イベント) を最後に送った結果を取得する。送れなかったときは、その理由と相手を返す",
    responses: {
      200: {
        description: "Successful response",
        content: {
          "application/json": {
            schema: resolver(slackNotificationResultsSchema),
          },
        },
      },
      401: { description: "Unauthorized" },
      403: { description: "Forbidden" },
      404: { description: "Not Found" },
      500: { description: "Internal Server Error" },
    },
    security: [{ bearer: [] }],
  }),
  validator("param", groupParamSchema),
  authentication,
  authorize("group.update", groupOf("groupId")),
  groupExists("groupId"),
  async (c) => {
    const groupId = c.req.param("groupId");
    const { dayduty, events } = await notificationResultsOf(groupId);

    const results: Results = {};
    if (dayduty) {
      const failedIds = dayduty.failed_member_ids ?? [];
      const names = await namesOf(groupId, failedIds);
      results.dayduty = {
        date: dayduty.date,
        failed: dayduty.failed,
        reason: dayduty.reason,
        failedMembers: failedIds.map((id) => ({
          id,
          name: names.get(id) ?? null,
        })),
      };
    }
    if (events) {
      results.events = {
        date: events.date,
        failed: events.failed,
        reason: events.reason,
        channelId: events.channel_id ?? "",
      };
    }

    return c.json<Results>(results);
  },
);
