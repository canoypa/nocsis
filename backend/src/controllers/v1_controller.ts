import { Hono } from "hono";

import { classesRoutes } from "./v1/classes_controller.js";
import { clientErrorsRoutes } from "./v1/client_errors_controller.js";
import { daydutRoutes } from "./v1/dayduty_controller.js";
import { displayPairingsRoutes } from "./v1/display_pairings_controller.js";
import { displaysRoutes } from "./v1/displays_controller.js";
import { eventsRoutes } from "./v1/events_controller.js";
import { groupCalendarsRoutes } from "./v1/group_calendars_controller.js";
import { groupRoutes } from "./v1/group_controller.js";
import { meRoutes } from "./v1/me_controller.js";
import { membersRoutes } from "./v1/members_controller.js";
import { municipalitiesRoutes } from "./v1/municipalities_controller.js";
import { slackChannelsRoutes } from "./v1/slack_channels_controller.js";
import { slackIntegrationRoutes } from "./v1/slack_integration_controller.js";
import { slackLinksRoutes } from "./v1/slack_links_controller.js";
import { slackMembersRoutes } from "./v1/slack_members_controller.js";
import { slackNotificationResultsRoutes } from "./v1/slack_notification_results_controller.js";
import { teachersRoutes } from "./v1/teachers_controller.js";
import { weatherRoutes } from "./v1/weather_controller.js";

const v1Routes = new Hono();

v1Routes.route("/groups", groupRoutes);
v1Routes.route("/groups", groupCalendarsRoutes);
v1Routes.route("/groups", classesRoutes);
v1Routes.route("/groups", daydutRoutes);
v1Routes.route("/groups", displaysRoutes);
v1Routes.route("/groups", eventsRoutes);
v1Routes.route("/groups", membersRoutes);
v1Routes.route("/groups", slackMembersRoutes);
v1Routes.route("/groups", slackLinksRoutes);
v1Routes.route("/groups", slackIntegrationRoutes);
v1Routes.route("/groups", slackChannelsRoutes);
v1Routes.route("/groups", slackNotificationResultsRoutes);
v1Routes.route("/groups", teachersRoutes);
v1Routes.route("/groups", weatherRoutes);
v1Routes.route("/display-pairings", displayPairingsRoutes);
v1Routes.route("/me", meRoutes);
v1Routes.route("/municipalities", municipalitiesRoutes);
v1Routes.route("/client-errors", clientErrorsRoutes);

export { v1Routes };
