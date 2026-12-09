import { HttpResponse, http } from "msw";
import { beforeEach, describe, expect, it, vi } from "vitest";

import {
  CALENDAR_EVENTS_URL,
  externalApiServer,
  IAM_GENERATE_ACCESS_TOKEN_URL,
  IMPERSONATED_ACCESS_TOKEN,
  TEST_ACCESS_TOKEN,
  useExternalApiServer,
} from "../../tests/helpers/external_apis.js";

useExternalApiServer();

// インスタンスをテストごとに捨てる
const importClient = async () => {
  vi.resetModules();
  return await import("./google_calendar_client.js");
};

describe("calendarReaderEmail", () => {
  it("動いているプロジェクトの events-reader を返すこと", async () => {
    const { calendarReaderEmail } = await importClient();

    expect(calendarReaderEmail()).toBe(
      "events-reader@demo-nocsis.iam.gserviceaccount.com",
    );
  });
});

describe("getCalendarClient", () => {
  let tokenRequests: {
    account: string;
    authorization: string | null;
    body: unknown;
  }[];
  let calendarAuthorizations: (string | null)[];

  beforeEach(() => {
    tokenRequests = [];
    calendarAuthorizations = [];
    externalApiServer.use(
      http.post(IAM_GENERATE_ACCESS_TOKEN_URL, async ({ params, request }) => {
        tokenRequests.push({
          account: String(params.account),
          authorization: request.headers.get("authorization"),
          body: await request.json(),
        });
        return HttpResponse.json({
          accessToken: IMPERSONATED_ACCESS_TOKEN,
          expireTime: new Date(Date.now() + 3600 * 1000).toISOString(),
        });
      }),
      http.get(CALENDAR_EVENTS_URL, ({ request }) => {
        calendarAuthorizations.push(request.headers.get("authorization"));
        return HttpResponse.json({ items: [] });
      }),
    );
  });

  it("実行環境の認証で events-reader になりすまし、予定を読むだけのトークンで呼ぶこと", async () => {
    const { getCalendarClient } = await importClient();

    const client = await getCalendarClient();
    await client.events.list({ calendarId: "calendar-id" });

    expect(tokenRequests).toEqual([
      {
        account:
          "events-reader@demo-nocsis.iam.gserviceaccount.com:generateAccessToken",
        authorization: `Bearer ${TEST_ACCESS_TOKEN}`,
        body: expect.objectContaining({
          scope: ["https://www.googleapis.com/auth/calendar.events.readonly"],
        }),
      },
    ]);
    expect(calendarAuthorizations).toEqual([
      `Bearer ${IMPERSONATED_ACCESS_TOKEN}`,
    ]);
  });

  it("2回目以降は同じインスタンスを返し、トークンを取り直さないこと", async () => {
    const { getCalendarClient } = await importClient();

    const first = await getCalendarClient();
    await first.events.list({ calendarId: "calendar-id" });
    const second = await getCalendarClient();
    await second.events.list({ calendarId: "calendar-id" });

    expect(second).toBe(first);
    expect(tokenRequests).toHaveLength(1);
  });

  it("起動直後に同時に呼ばれても、同じインスタンスを返すこと", async () => {
    const { getCalendarClient } = await importClient();

    const [first, second] = await Promise.all([
      getCalendarClient(),
      getCalendarClient(),
    ]);

    expect(second).toBe(first);
  });

  describe("なりすましを許されていない場合", () => {
    it("カレンダーを呼ばずにエラーになること", async () => {
      externalApiServer.use(
        http.post(IAM_GENERATE_ACCESS_TOKEN_URL, () =>
          HttpResponse.json(
            {
              error: {
                code: 403,
                message:
                  "Permission 'iam.serviceAccounts.getAccessToken' denied",
                status: "PERMISSION_DENIED",
              },
            },
            { status: 403 },
          ),
        ),
      );
      const { getCalendarClient } = await importClient();

      const client = await getCalendarClient();

      await expect(
        client.events.list({ calendarId: "calendar-id" }),
      ).rejects.toThrow("unable to impersonate");
      expect(calendarAuthorizations).toHaveLength(0);
    });
  });
});
