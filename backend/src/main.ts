import { serve } from "@hono/node-server";

if (process.env.NODE_ENV !== "production") {
  process.env.FIREBASE_AUTH_EMULATOR_HOST ??= "localhost:9099";
  process.env.FIRESTORE_EMULATOR_HOST ??= "localhost:8888";
}

// Firestore は読み込んだときに接続先を決めるので、エミュレータの指定より後に読み込む。
const { connectFirestoreAhead } = await import("./clients/firebase.js");
const { app } = await import("./routes.js");

if (process.env.NODE_ENV !== "production") {
  const { generateOpenapiSpec } = await import("./generate_openapi_spec.js");
  await generateOpenapiSpec(app);
}

const port = 8080;
console.log(`Server is running on http://localhost:${port}`);

serve({
  fetch: app.fetch,
  port,
});

// 待ち受けの開始はこれを待たない。待つと起動がその分延びるだけになる
void connectFirestoreAhead();
