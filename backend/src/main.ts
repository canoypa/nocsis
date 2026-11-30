import { serve } from "@hono/node-server";

import { connectFirestoreAhead } from "./clients/firebase.js";
import { generateOpenapiSpec } from "./generate_openapi_spec.js";
import { app } from "./routes.js";

if (process.env.NODE_ENV !== "production") {
  process.env.FIREBASE_AUTH_EMULATOR_HOST = "localhost:9099";
  process.env.FIRESTORE_EMULATOR_HOST = "localhost:8888";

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
