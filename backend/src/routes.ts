import { Scalar } from "@scalar/hono-api-reference";
import { Hono } from "hono";
import { openAPIRouteHandler } from "hono-openapi";
import { cors } from "hono/cors";
import { HTTPException } from "hono/http-exception";
import { timeout } from "hono/timeout";

import { v1Routes } from "./controllers/v1_controller.js";
import { skipAuthorization } from "./middlewares/authorize.js";
import { CLIENT_COMMIT_HEADER, logRequest } from "./middlewares/log_request.js";
import { reportError } from "./middlewares/report_error.js";

const allowHeaders = ["Content-Type", "Authorization", CLIENT_COMMIT_HEADER];

/**
 * 応答するまでの上限。画面が待つ上限 (frontend の TimeoutInterceptor) より短くし、
 * 画面が打ち切る前に失敗を返して、Error Reporting に残す
 */
export const API_TIMEOUT_MS = 20_000;

export const app = new Hono({
  strict: false, // パス末尾のスラッシュ有無を区別しない
}).basePath("/api");

app.use(
  "/*",
  cors(
    process.env.NODE_ENV === "production"
      ? {
          origin: ["https://nocsis.app"],
          allowHeaders,
        }
      : {
          origin: "*",
          allowHeaders,
          credentials: true,
        },
  ),
);

app.use("/*", logRequest);
app.onError(reportError);
app.use(
  "/v1/*",
  timeout(
    API_TIMEOUT_MS,
    (c) =>
      new HTTPException(504, {
        message: `${c.req.method} ${c.req.path} が上限の時間を超えました`,
      }),
  ),
);

app.route("/v1", v1Routes);

// 認証も Firestore も使わない。外から定期的に叩かれるたびに、検証や読み取りの料金をかけない
app.get(
  "/health",
  skipAuthorization("外から叩いて動いているかを見るだけで、リソースを扱わない"),
  (c) => c.text("OK"),
);

if (process.env.NODE_ENV !== "production") {
  const devOnly = skipAuthorization(
    "本番では登録しない、API の説明だけのページ",
  );

  app.get(
    "/api-spec",
    devOnly,
    openAPIRouteHandler(app, {
      documentation: {
        components: {
          securitySchemes: {
            bearer: {
              type: "http",
              scheme: "bearer",
              description: "Firebase JWT token",
            },
          },
        },
      },
    }),
  );
  app.get("/api-doc", devOnly, Scalar({ url: "/api/api-spec" }));
}
