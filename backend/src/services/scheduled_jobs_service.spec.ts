import { DateTime } from "luxon";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { firestore } from "../clients/firebase.js";
import { runScheduledJobs } from "./scheduled_jobs_service.js";
import { fetchSecret } from "./secret_manager_service.js";

const { postMessage } = vi.hoisted(() => ({ postMessage: vi.fn() }));

// Slack と Secret Manager は外のサービス。Secret Manager を msw で返すと
// Firestore エミュレータ (gRPC) が止まるので、ここでは結果だけを差し替える
vi.mock("@slack/web-api", () => ({
  WebClient: class {
    chat = { postMessage: (args: unknown) => postMessage(args) };
  },
}));
vi.mock("./secret_manager_service.js", () => ({ fetchSecret: vi.fn() }));

const GROUP_ID = "test_group_hourly";
const group = firestore.collection("groups").doc(GROUP_ID);

const at = (iso: string) => {
  const date = DateTime.fromISO(iso);
  if (!date.isValid) throw new Error(`無効な日付です: ${iso}`);
  return date;
};

const deleteAll = async (query: FirebaseFirestore.Query) => {
  for (const doc of (await query.get()).docs) await doc.ref.delete();
};

describe("runScheduledJobs", () => {
  beforeEach(async () => {
    vi.mocked(fetchSecret).mockResolvedValue("token");
    postMessage.mockResolvedValue({ ok: true });
    await group.set({ name: "Test Group", dayduty_start_date: "2026-11-30" });
    await firestore.collection("classmates").doc("hourly_A").set({
      group_id: GROUP_ID,
      role: "student",
      stuNo: 1,
      name: "A",
      slackUserId: "slack_A",
    });
  });

  afterEach(async () => {
    vi.mocked(fetchSecret).mockReset();
    postMessage.mockReset();
    await group.delete();
    await firestore.collection("classmates").doc("hourly_A").delete();
    // ほかのテストが残したグループにも書くので、すべてのグループから消す
    await deleteAll(firestore.collectionGroup("dayduty_days"));
    await deleteAll(firestore.collectionGroup("dayduty_members"));
  });

  const channels = () =>
    postMessage.mock.calls.map(([args]) => args.channel as string);

  it("日本時間の7時台は、帳簿を書いて日直を知らせること", async () => {
    // 日本時間では 2026-12-02 の 7:05
    const failed = await runScheduledJobs(at("2026-12-01T22:05:00Z"));

    expect(failed).toEqual([]);
    expect(channels()).toContain("slack_A");
    expect((await group.collection("dayduty_days").get()).size).toBe(1);
  });

  it("ほかの時は、帳簿だけを書き、知らせないこと", async () => {
    // 日本時間では 2026-12-02 の 8:05
    await runScheduledJobs(at("2026-12-01T23:05:00Z"));

    expect(postMessage).not.toHaveBeenCalled();
    expect((await group.collection("dayduty_days").get()).size).toBe(1);
  });

  it("知らせられなかったときは、その仕事を失敗として返し、帳簿は書くこと", async () => {
    postMessage.mockRejectedValue(new Error("slack error"));

    const failed = await runScheduledJobs(at("2026-12-01T22:05:00Z"));

    expect(failed).toEqual(["dayduty-notify"]);
    expect((await group.collection("dayduty_days").get()).size).toBe(1);
  });
});
