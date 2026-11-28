import { Hono } from "hono";
import { bearerAuth } from "hono/bearer-auth";
import { DateTime } from "luxon";

import { skipAuthorization } from "../../middlewares/authorize.js";
import { runHourlyJobs } from "../../services/hourly_jobs_service.js";
import { verifySchedulerToken } from "../../services/scheduler_token_service.js";

export const jobsRoutes = new Hono();

jobsRoutes.post(
  "/hourly",
  bearerAuth({ verifyToken: (token) => verifySchedulerToken(token) }),
  skipAuthorization(
    "Cloud Scheduler だけが呼ぶ。呼び手はトークンの SA で確かめる",
  ),
  async (c) => {
    const failed = await runHourlyJobs(DateTime.now());
    return c.json({ failed }, failed.length === 0 ? 200 : 500);
  },
);
