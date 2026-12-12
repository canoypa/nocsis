import { afterEach, beforeEach, expect, it, vi } from "vitest";

import { skipAuthorization } from "./middlewares/authorize.js";
import { API_TIMEOUT_MS, app } from "./routes.js";

app.get(
  "/v1/test-never-responds",
  skipAuthorization("上限を確かめるためだけのルート"),
  () => new Promise<Response>(() => {}),
);

beforeEach(() => vi.useFakeTimers());
afterEach(() => vi.useRealTimers());

it("上限の時間までに応答できなければ、504 を返して Error Reporting に残すこと", async () => {
  const log = vi.spyOn(console, "log").mockImplementation(() => {});

  const res = app.request("/api/v1/test-never-responds");
  await vi.advanceTimersByTimeAsync(API_TIMEOUT_MS);

  expect((await res).status).toBe(504);
  const reported = log.mock.calls
    .map((call) => JSON.parse(String(call[0])))
    .filter((entry) => entry.severity === "ERROR");
  expect(reported).toHaveLength(1);
});
