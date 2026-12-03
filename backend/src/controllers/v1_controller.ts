import { Hono } from "hono";

import { classesRoutes } from "./v1/classes_controller.js";
import { clientErrorsRoutes } from "./v1/client_errors_controller.js";
import { daydutRoutes } from "./v1/dayduty_controller.js";
import { displayPairingsRoutes } from "./v1/display_pairings_controller.js";
import { displaysRoutes } from "./v1/displays_controller.js";
import { eventsRoutes } from "./v1/events_controller.js";
import { groupRoutes } from "./v1/group_controller.js";
import { meRoutes } from "./v1/me_controller.js";
import { membersRoutes } from "./v1/members_controller.js";
import { slackRoutes } from "./v1/slack_controller.js";
import { weatherRoutes } from "./v1/weather_controller.js";

const v1Routes = new Hono();

v1Routes.route("/groups", groupRoutes);
v1Routes.route("/groups", classesRoutes);
v1Routes.route("/groups", daydutRoutes);
v1Routes.route("/groups", displaysRoutes);
v1Routes.route("/groups", eventsRoutes);
v1Routes.route("/groups", membersRoutes);
v1Routes.route("/groups", slackRoutes);
v1Routes.route("/groups", weatherRoutes);
v1Routes.route("/display-pairings", displayPairingsRoutes);
v1Routes.route("/me", meRoutes);
v1Routes.route("/client-errors", clientErrorsRoutes);

export { v1Routes };
