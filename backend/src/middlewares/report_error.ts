import { inspect } from "node:util";

import type { Context, ErrorHandler } from "hono";
import { routePath } from "hono/route";

const REPORTED_ERROR_EVENT =
  "type.googleapis.com/google.devtools.clouderrorreporting.v1beta1.ReportedErrorEvent";

// `    at fn (file:line:col)` と、関数名の無い `    at file:line:col`
const STACK_FRAME = /^\s+at (?:(.+?) \()?(.+?):(\d+):\d+\)?$/m;

const stackOf = (value: unknown): string =>
  value instanceof Error ? (value.stack ?? String(value)) : inspect(value);

const causesOf = (error: unknown): string[] => {
  const causes: string[] = [];
  let cause = error instanceof Error ? error.cause : undefined;
  while (cause != null && causes.length < 5) {
    causes.push(stackOf(cause));
    cause = cause instanceof Error ? cause.cause : undefined;
  }
  return causes;
};

/**
 * Error Reporting が拾う形で、1行の JSON にして書く
 *
 * console.error(error) のままだと、Cloud Logging が改行ごとに別のエントリーに分ける。
 * reportLocation をスタックの解析に任せないのは、スタックの無いエラーや、ZodError のように複数行のメッセージを持つエラーも載せるため
 */
const report = (error: unknown, c: Context) => {
  const message = stackOf(error);
  const route = routePath(c);
  const frame = STACK_FRAME.exec(message);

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
        reportLocation: frame
          ? {
              filePath: frame[2],
              lineNumber: Number(frame[3]),
              functionName: frame[1] ?? "<anonymous>",
            }
          : {
              filePath: "unknown",
              lineNumber: 0,
              functionName: `${c.req.method} ${route}`,
            },
      },
      causes: causesOf(error),
    }),
  );
};

export const reportError: ErrorHandler = (error, c) => {
  if ("getResponse" in error) {
    const res = error.getResponse();
    if (res.status >= 500) report(error, c);
    return c.newResponse(res.body, res);
  }

  report(error, c);
  return c.text("Internal Server Error", 500);
};
