import { inspect } from "node:util";

import type { Context, ErrorHandler } from "hono";
import { HTTPException } from "hono/http-exception";
import { routePath } from "hono/route";

const REPORTED_ERROR_EVENT =
  "type.googleapis.com/google.devtools.clouderrorreporting.v1beta1.ReportedErrorEvent";

const STACK_FRAME = /\n\s+at /;

const stackOf = (error: unknown): string =>
  error instanceof Error ? (error.stack ?? String(error)) : inspect(error);

const causesOf = (error: unknown): string[] => {
  const causes: string[] = [];
  let cause = error instanceof Error ? error.cause : undefined;
  while (cause !== undefined && causes.length < 5) {
    causes.push(stackOf(cause));
    cause = cause instanceof Error ? cause.cause : undefined;
  }
  return causes;
};

/**
 * Error Reporting が拾う形で、1行の JSON にして書く
 *
 * console.error(error) のままだと、Cloud Logging が改行ごとに別のエントリーに分ける
 */
const report = (error: unknown, c: Context) => {
  const message = stackOf(error);
  const route = routePath(c);

  console.log(
    JSON.stringify({
      severity: "ERROR",
      "@type": REPORTED_ERROR_EVENT,
      message,
      serviceContext: {
        service: "backend",
        version: process.env.K_REVISION ?? "local",
      },
      context: {
        httpRequest: { method: c.req.method, url: route },
        ...(STACK_FRAME.test(message)
          ? {}
          : {
              reportLocation: {
                filePath: "unknown",
                lineNumber: 0,
                functionName: `${c.req.method} ${route}`,
              },
            }),
      },
      causes: causesOf(error),
    }),
  );
};

export const reportError: ErrorHandler = (error, c) => {
  if (error instanceof HTTPException) {
    if (error.status >= 500) report(error, c);

    const res = error.getResponse();
    return c.newResponse(res.body, res);
  }

  report(error, c);
  return c.text("Internal Server Error", 500);
};
