// 使い方: tsx --import ./e2e/fake_external_apis.ts src/main.ts
import { generateKeyPairSync } from "node:crypto";
import { rmSync, writeFileSync } from "node:fs";
import { registerHooks } from "node:module";
import { tmpdir } from "node:os";
import { join } from "node:path";

import { DateTime } from "luxon";
import { getResponse, HttpResponse, http } from "msw";

import { secretManagerClient } from "../src/clients/secret_manager.js";
import { AppConfig } from "../src/config/app_config.js";

// 鍵をリポジトリに置かない。JWT の署名に本物の RSA 鍵が要るので起動のたびに作る。
const { privateKey } = generateKeyPairSync("rsa", {
  modulusLength: 2048,
  privateKeyEncoding: { type: "pkcs8", format: "pem" },
  publicKeyEncoding: { type: "spki", format: "pem" },
});
// カレンダーは実行環境の認証 (ADC) で events-reader になりすまして読む。開発者の gcloud の認証を拾わせない
const credentialsPath = join(
  tmpdir(),
  `nocsis-e2e-credentials-${process.pid}.json`,
);
writeFileSync(
  credentialsPath,
  JSON.stringify({
    type: "service_account",
    client_email: "e2e@example.iam.gserviceaccount.com",
    private_key: privateKey,
  }),
);
process.env.GOOGLE_APPLICATION_CREDENTIALS = credentialsPath;
process.on("exit", () => rmSync(credentialsPath, { force: true }));

const secrets: Record<string, string> = {
  // scripts/seed.ts のグループを Slack と連携させ、メンバーの画面に Slack アカウントの欄を出す
  "group_test_group-slack_token": "xoxb-e2e",
  // 画面で登録したトークンを暗号化する鍵。起動のたびに作らないのは、手元でエミュレータの
  // データを残したまま流し直すと、前の鍵で暗号化したトークンを読めなくなるため
  TOKEN_ENCRYPTION_KEY: Buffer.alloc(32, "e2e").toString("base64"),
};

// Secret Manager は msw で差し替えない。クライアントが gRPC で fetch を通らない。
// main.ts と同じモジュールのインスタンスなので、ここで差し替えれば backend に効く。
secretManagerClient.accessSecretVersion = (async ({
  name,
}: {
  name: string;
}) => {
  const secretName = name.split("/").at(-3) ?? "";
  const data = secrets[secretName];
  if (data === undefined)
    throw new Error(`E2E に偽のシークレットがありません: ${name}`);
  // バージョンを指して読む呼び出しは、返事の name から読んだバージョンを知る
  return [
    {
      name: name.replace(/\/versions\/latest$/, "/versions/1"),
      payload: { data: Buffer.from(data) },
    },
  ];
}) as unknown as typeof secretManagerClient.accessSecretVersion;

// frontend/integration_test/app_test.dart が個人の設定で連携する Google アカウント。
// エミュレータのプロジェクトには OAuth クライアントが無いので、偽の ID を足す
const GOOGLE_CLIENT_ID = "e2e.apps.googleusercontent.com";
AppConfig.GOOGLE_OAUTH_CLIENT_IDS[
  process.env.GOOGLE_CLOUD_PROJECT ?? process.env.GCLOUD_PROJECT ?? ""
] = GOOGLE_CLIENT_ID;
const googleAccessToken = "e2e-google-access-token";

/** scripts/seed.ts のグループが指すカレンダー ID ごとの予定名 */
const calendarTitles: Record<string, string[]> = {
  classes: ["E2E 国語", "E2E 数学"],
  events: ["E2E 遠足"],
};

// 期間内の毎日に予定を置く。日付を固定しないのは、画面が「今日」を基準に表示するため。
const calendarEvents = (calendarId: string, url: URL) => {
  const zone = "Asia/Tokyo";
  const now = DateTime.now().setZone(zone);
  const from = DateTime.fromISO(url.searchParams.get("timeMin") ?? "", {
    zone,
  });
  const to = DateTime.fromISO(url.searchParams.get("timeMax") ?? "", { zone });
  const first = (from.isValid ? from : now).startOf("day");
  const last = to.isValid ? to : first.plus({ days: 7 });

  const items = [];
  for (let day = first; day < last && items.length < 100;) {
    for (const [i, summary] of (calendarTitles[calendarId] ?? []).entries()) {
      const start = day.set({ hour: 9 + i });
      items.push({
        id: `${calendarId}-${start.toFormat("yyyyMMddHH")}`,
        summary,
        start: { dateTime: start.toISO() },
        end: { dateTime: start.plus({ minutes: 50 }).toISO() },
      });
    }
    day = day.plus({ days: 1 });
  }
  return { accessRole: "reader", items };
};

const handlers = [
  http.post("https://oauth2.googleapis.com/token", () =>
    HttpResponse.json({
      access_token: "e2e",
      token_type: "Bearer",
      expires_in: 3600,
    }),
  ),
  http.post(
    "https://iamcredentials.googleapis.com/v1/projects/-/serviceAccounts/:account",
    () =>
      HttpResponse.json({
        accessToken: "e2e-impersonated",
        expireTime: new Date(Date.now() + 3600 * 1000).toISOString(),
      }),
  ),
  http.post("https://oauth2.googleapis.com/tokeninfo", ({ request }) =>
    request.headers.get("authorization") === `Bearer ${googleAccessToken}`
      ? HttpResponse.json({
          aud: GOOGLE_CLIENT_ID,
          sub: "e2e-google-user",
          email: "google@example.com",
          email_verified: "true",
          expires_in: 3600,
          scope: "openid email",
        })
      : HttpResponse.json({ error: "invalid_token" }, { status: 400 }),
  ),
  http.get(
    "https://www.googleapis.com/calendar/v3/calendars/:calendarId/events",
    ({ params, request }) =>
      HttpResponse.json(
        calendarEvents(String(params.calendarId), new URL(request.url)),
      ),
  ),
  // frontend/integration_test/app_test.dart が Slack 連携の画面で登録するトークンも、
  // 上の偽のシークレットのトークンも、同じワークスペースのものとして受け付ける
  http.post("https://slack.com/api/auth.test", () =>
    HttpResponse.json(
      {
        ok: true,
        team: "E2E 小学校",
        team_id: "TE2E0001",
        url: "https://e2e-shogakko.slack.com/",
        user: "nocsis",
      },
      {
        headers: {
          "x-oauth-scopes":
            "chat:write,chat:write.customize,users:read,channels:read",
        },
      },
    ),
  ),
  // scripts/seed.ts のグループの送り先 ("slack") と、frontend/integration_test/app_test.dart が
  // 送り先を替える先
  http.post("https://slack.com/api/conversations.list", () =>
    HttpResponse.json({
      ok: true,
      channels: [
        { id: "slack", name: "e2e-お知らせ", is_member: true },
        { id: "CE2E0002", name: "e2e-行事", is_member: true },
      ],
      response_metadata: { next_cursor: "" },
    }),
  ),
  http.post("https://slack.com/api/users.list", () =>
    HttpResponse.json({
      ok: true,
      members: [
        {
          id: "UE2E0001",
          name: "e2e-ichiro",
          profile: { display_name: "E2E 一郎", real_name: "E2E 一郎" },
        },
      ],
      response_metadata: { next_cursor: "" },
    }),
  ),
  http.get("https://api.open-meteo.com/v1/forecast", () =>
    HttpResponse.json({
      current: { temperature_2m: 20, weather_code: 0 },
      hourly: {
        temperature_2m: Array.from({ length: 25 }, () => 20),
        precipitation_probability: Array.from({ length: 25 }, () => 0),
        weather_code: Array.from({ length: 25 }, () => 0),
      },
    }),
  ),
];

// msw/node の setupServer も msw の FetchInterceptor も使わない。どちらを入れても、
// firebase-admin が gRPC で話す Firestore エミュレータへの接続が返らなくなる。
// fetch だけを差し替えて handlers に流す。
const originalFetch = globalThis.fetch;
const fakedHosts = new Set([
  "oauth2.googleapis.com",
  "iamcredentials.googleapis.com",
  "www.googleapis.com",
  "api.open-meteo.com",
  "slack.com",
]);
globalThis.fetch = async (input, init) => {
  const url = new URL(input instanceof Request ? input.url : input);
  // 偽物の無い宛先は Request に包まずに渡す。node-fetch 流の init (ストリームの body
  // など) はネイティブの Request が受け付けない。
  if (!fakedHosts.has(url.hostname)) return originalFetch(input, init);

  const request = new Request(input, init);
  const response = await getResponse(handlers, request.clone());
  if (response) return response;
  // 偽のトークンを本物の Slack に送らない
  if (url.hostname === "slack.com")
    return HttpResponse.json({ ok: false, error: "not_faked" });
  return originalFetch(request);
};

// googleapis の HTTP クライアント (gaxios) は fetch ではなく node-fetch を読み込むので、
// node-fetch を上の fetch に向ける。
const nodeFetchShim = `data:text/javascript,export default (...args) => globalThis.fetch(...args);`;
registerHooks({
  resolve: (specifier, context, nextResolve) =>
    specifier === "node-fetch"
      ? { url: nodeFetchShim, shortCircuit: true }
      : nextResolve(specifier, context),
});
