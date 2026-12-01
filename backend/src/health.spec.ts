import { describe, expect, it } from "vitest";

import { app } from "./routes.js";

describe("GET /api/health", () => {
  it("認証なしで200が返されること", async () => {
    const response = await app.request("/api/health");

    expect(response.status).toBe(200);
  });
});
