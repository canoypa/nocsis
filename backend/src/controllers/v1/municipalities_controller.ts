import { Hono } from "hono";
import { describeRoute, resolver } from "hono-openapi";
import type { z } from "zod";

import {
  type AuthenticatedEnv,
  authentication,
} from "../../middlewares/authenticate.js";
import { skipAuthorization } from "../../middlewares/authorize.js";
import { municipalitiesSchema } from "../../resources/v1/municipalities.js";
import { municipalities } from "../../services/municipality_service.js";

export const municipalitiesRoutes = new Hono<AuthenticatedEnv>();

type MunicipalitiesResponse = z.infer<typeof municipalitiesSchema>;

municipalitiesRoutes.get(
  "/",
  describeRoute({
    description: "天気の地点に選べる市区町村の一覧を取得する",
    responses: {
      200: {
        description: "Successful response",
        content: {
          "application/json": { schema: resolver(municipalitiesSchema) },
        },
      },
      401: { description: "Unauthorized" },
      500: { description: "Internal Server Error" },
    },
    security: [{ bearer: [] }],
  }),
  authentication,
  skipAuthorization("だれが読んでも同じ公開の一覧"),
  (c) =>
    c.json<MunicipalitiesResponse>({
      items: municipalities.map(({ code, prefecture, name }) => ({
        code,
        prefecture,
        name,
      })),
    }),
);
