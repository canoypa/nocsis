import { HttpResponse, http } from "msw";
import { describe, expect, it } from "vitest";

import {
  CALENDAR_EVENTS_URL,
  externalApiServer,
  useExternalApiServer,
} from "../../tests/helpers/external_apis.js";
import { canReadCalendar } from "./calendar_access_service.js";

useExternalApiServer();

const googleError = (code: number, status: string) =>
  HttpResponse.json(
    { error: { code, message: status, status } },
    { status: code },
  );

describe("canReadCalendar", () => {
  it("予定を読めれば true を返す", async () => {
    let calendarId: string | undefined;
    externalApiServer.use(
      http.get(CALENDAR_EVENTS_URL, ({ params }) => {
        calendarId = String(params.calendarId);
        return HttpResponse.json({ items: [] });
      }),
    );

    expect(await canReadCalendar("class@group.calendar.google.com")).toBe(true);
    expect(calendarId).toBe("class@group.calendar.google.com");
  });

  it("共有されていない (404) なら false を返す", async () => {
    externalApiServer.use(
      http.get(CALENDAR_EVENTS_URL, () => googleError(404, "NOT_FOUND")),
    );

    expect(await canReadCalendar("other@group.calendar.google.com")).toBe(
      false,
    );
  });

  it("Google の障害は、読めないことにせずエラーにする", async () => {
    externalApiServer.use(
      http.get(CALENDAR_EVENTS_URL, () => googleError(500, "INTERNAL")),
    );

    await expect(
      canReadCalendar("class@group.calendar.google.com"),
    ).rejects.toThrow();
  });
});
