import type { Context } from "hono";
import { createMiddleware } from "hono/factory";
import { matchedRoutes, routePath } from "hono/route";
import { METHOD_NAME_ALL } from "hono/router";

export const CLIENT_COMMIT_HEADER = "X-Client-Commit";

const SHA = /^[0-9a-f]{40}$/;

// ハンドラは get などで、ミドルウェアは use で登録する前提で、use 以外で最初にマッチしたルートを応えたものとみなす。
// routePath(c) を使わないのは、途中のミドルウェアが返すとそのパターンになり、Hono v5 では next() の後にこのミドルウェアの位置へ戻るから。
// routePath(c, -1) を使わないのは、/members/order と /members/:memberId の両方にマッチすると、応えていない後者を指すから
const requestedRoute = (c: Context): string =>
  matchedRoutes(c).find(({ method }) => method !== METHOD_NAME_ALL)?.path ??
  routePath(c, -1);

/**
 * どの版の画面から来たリクエストかをログに残す
 *
 * ヘッダーが無いのは、ヘッダーを付ける前の版か、CI 以外でビルドした画面
 */
export const logRequest = createMiddleware(async (c, next) => {
  await next();

  const commit = c.req.header(CLIENT_COMMIT_HEADER);

  console.log(
    JSON.stringify({
      severity: "INFO",
      message: "リクエストを受けた",
      method: c.req.method,
      route: requestedRoute(c),
      status: c.res.status,
      clientCommit:
        commit === undefined ? null : SHA.test(commit) ? commit : "invalid",
    }),
  );
});
