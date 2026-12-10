import { Hono } from "hono";
import { describeRoute, resolver, validator } from "hono-openapi";
import { HTTPException } from "hono/http-exception";
import { z } from "zod";

import { firestore } from "../../clients/firebase.js";
import { authentication } from "../../middlewares/authenticate.js";
import {
  type AuthorizedEnv,
  authorize,
  groupOf,
} from "../../middlewares/authorize.js";
import { groupName, groupSchema } from "../../resources/v1/groups.js";
import { findMunicipality } from "../../services/municipality_service.js";

export const groupRoutes = new Hono<AuthorizedEnv>();

const paramSchema = z
  .object({
    id: z.string().meta({ description: "ID" }),
  })
  .meta({
    description: "グループのIDを指定するパラメータ",
  });

// カレンダー ID は、読めるかを確かめてから保存する calendars の API でだけ変える
const patchJsonSchema = groupSchema
  .omit({
    id: true,
    classes_calendar_id: true,
    events_calendar_id: true,
    weather_point: true,
    dayduty_start_date: true,
  })
  .extend({
    name: groupName.meta({ description: "名前。50文字まで" }),
    weather_municipality_code: z
      .string()
      .refine((code) => findMunicipality(code) !== undefined, {
        message: "一覧にない市区町村コードです",
      })
      .meta({
        description: "天気を取る市区町村の全国地方公共団体コード",
      }),
    // 読むときの既定値を、送られなかった項目に書き込まない
    dayduty_notification_enabled: z
      .boolean()
      .meta({ description: "日直を Slack で知らせるか" }),
    event_notification_enabled: z
      .boolean()
      .meta({ description: "当日のイベントを Slack で知らせるか" }),
  })
  .partial()
  .refine((data) => Object.keys(data).length > 0)
  .meta({
    $id: "GroupPatchJson",
    description: "グループの更新に使用するJSONデータ",
  });
type GroupResponse = z.infer<typeof groupSchema>;

groupRoutes
  .get(
    "/:id",
    describeRoute({
      description: "グループを取得する",
      responses: {
        200: {
          description: "Successful response",
          content: {
            "application/json": { schema: resolver(groupSchema) },
          },
        },
        401: {
          description: "Unauthorized",
        },
        403: {
          description: "Forbidden",
        },
        404: {
          description: "Not Found",
        },
        500: {
          description: "Internal Server Error",
        },
      },
      security: [{ bearer: [] }],
    }),
    validator("param", paramSchema),
    authentication,
    authorize("group.read", groupOf("id")),
    async (c) => {
      const groupId = c.req.param("id");

      // binding が残ったまま、グループが消えていることがある
      const groupSnapshot = await firestore
        .collection("groups")
        .doc(groupId)
        .get();
      if (!groupSnapshot.exists) {
        throw new HTTPException(404, { message: "グループが存在しません。" });
      }

      const group = groupSchema.parse({
        id: groupSnapshot.id,
        ...groupSnapshot.data(),
      });

      return c.json<GroupResponse>(group);
    },
  )
  .patch(
    "/:id",
    describeRoute({
      description: "グループを更新する",
      responses: {
        200: {
          description: "Successful response",
          content: {
            "application/json": { schema: resolver(groupSchema) },
          },
        },
        400: {
          description: "Bad Request",
        },
        401: {
          description: "Unauthorized",
        },
        403: {
          description: "Forbidden",
        },
        404: {
          description: "Not Found",
        },
        500: {
          description: "Internal Server Error",
        },
      },
      security: [{ bearer: [] }],
    }),
    validator("param", paramSchema),
    authentication,
    authorize("group.update", groupOf("id")),
    // 権限の無い相手に、本文の検証結果 (400) を先に返さない
    validator("json", patchJsonSchema),
    async (c) => {
      const groupId = c.req.param("id");
      const { weather_municipality_code, ...data } = c.req.valid("json");

      const groupRef = firestore.collection("groups").doc(groupId);

      // binding が残ったまま、グループが消えていることがある
      const groupSnapshot = await groupRef.get();
      if (!groupSnapshot.exists) {
        throw new HTTPException(404, { message: "グループが存在しません。" });
      }

      const municipality =
        weather_municipality_code === undefined
          ? undefined
          : findMunicipality(weather_municipality_code);
      await groupRef.update({
        ...data,
        ...(municipality && {
          weather_point: {
            lat: municipality.latitude,
            lon: municipality.longitude,
            municipality: {
              code: municipality.code,
              prefecture: municipality.prefecture,
              name: municipality.name,
            },
          },
        }),
      });

      const updatedGroupSnapshot = await groupRef.get();
      const updatedGroup = groupSchema.parse({
        id: updatedGroupSnapshot.id,
        ...updatedGroupSnapshot.data(),
      });

      return c.json<GroupResponse>(updatedGroup);
    },
  );
