import { Hono } from "hono";
import { HTTPException } from "hono/http-exception";
import { afterEach, describe, expect, it, vi } from "vitest";

import { logRequest } from "./log_request.js";
import { reportError } from "./report_error.js";

const REPORTED_ERROR_EVENT =
  "type.googleapis.com/google.devtools.clouderrorreporting.v1beta1.ReportedErrorEvent";

const app = new Hono()
  .use("*", logRequest)
  .get("/groups/:id/broken", () => {
    throw new Error("壊れた", { cause: new Error("元の原因") });
  })
  .get("/frameless", () => {
    const error = new TypeError("fetch failed");
    error.stack = "TypeError: fetch failed";
    throw error;
  })
  .get("/multiline", () => {
    throw new Error("1行目\n2行目");
  })
  .get("/not-found", () => {
    throw new HTTPException(404, { message: "ない" });
  })
  .get("/server-error", () => {
    throw new HTTPException(500, { message: "サーバーで失敗した" });
  });
app.onError(reportError);

const lines = (spy: { mock: { calls: unknown[][] } }) =>
  spy.mock.calls.map(([line]) => String(line));

const reportedErrors = (spy: { mock: { calls: unknown[][] } }) =>
  lines(spy)
    .map((line) => JSON.parse(line))
    .filter((entry) => entry["@type"] === REPORTED_ERROR_EVENT);

afterEach(() => {
  vi.restoreAllMocks();
});

describe("reportError", () => {
  it("スタックトレースを、改行を含まない1行の ReportedErrorEvent にすること", async () => {
    const log = vi.spyOn(console, "log").mockImplementation(() => {});
    const error = vi.spyOn(console, "error").mockImplementation(() => {});

    const res = await app.request("/groups/abc/broken");

    expect(res.status).toBe(500);
    expect(await res.text()).toBe("Internal Server Error");
    expect(error).not.toHaveBeenCalled();
    for (const line of lines(log)) expect(line).not.toContain("\n");

    const [entry] = reportedErrors(log);
    expect(entry).toMatchObject({
      severity: "ERROR",
      serviceContext: { service: "backend" },
      context: { httpRequest: { method: "GET", url: "/groups/:id/broken" } },
    });
    expect(entry.message).toMatch(/^Error: 壊れた\n\s+at /);
    expect(entry.context.reportLocation).toEqual({
      filePath: expect.stringContaining("report_error.spec.ts"),
      lineNumber: 14,
      functionName: expect.any(String),
    });
    expect(entry.causes).toEqual([
      expect.stringMatching(/^Error: 元の原因\n\s+at /),
    ]);
  });

  it("スタックの無いエラーには、ルートを reportLocation に入れること", async () => {
    const log = vi.spyOn(console, "log").mockImplementation(() => {});

    await app.request("/frameless");

    expect(reportedErrors(log)[0].context.reportLocation).toEqual({
      filePath: "unknown",
      lineNumber: 0,
      functionName: "GET /frameless",
    });
  });

  it("複数行のメッセージでも、最初のフレームを reportLocation に入れること", async () => {
    const log = vi.spyOn(console, "log").mockImplementation(() => {});

    await app.request("/multiline");

    const [entry] = reportedErrors(log);
    expect(entry.message).toMatch(/^Error: 1行目\n2行目\n\s+at /);
    expect(entry.context.reportLocation.filePath).toContain(
      "report_error.spec.ts",
    );
  });

  it("5xx の HTTPException は、そのレスポンスを返して報告すること", async () => {
    const log = vi.spyOn(console, "log").mockImplementation(() => {});

    const res = await app.request("/server-error");

    expect(res.status).toBe(500);
    expect(await res.text()).toBe("サーバーで失敗した");
    expect(reportedErrors(log)).toHaveLength(1);
  });

  it("4xx の HTTPException は報告しないこと", async () => {
    const log = vi.spyOn(console, "log").mockImplementation(() => {});

    const res = await app.request("/not-found");

    expect(res.status).toBe(404);
    expect(reportedErrors(log)).toEqual([]);
  });

  it("リクエストのログには 500 で残ること", async () => {
    const log = vi.spyOn(console, "log").mockImplementation(() => {});

    await app.request("/groups/abc/broken");

    const request = lines(log)
      .map((line) => JSON.parse(line))
      .find((entry) => entry.message === "リクエストを受けた");
    expect(request.status).toBe(500);
  });
});
