import { DateTime } from "luxon";
import {
  afterEach,
  beforeEach,
  describe,
  expect,
  it,
  onTestFinished,
  vi,
} from "vitest";

import { firestore } from "../clients/firebase.js";
import {
  runScheduledJob,
  UnknownScheduledJobError,
} from "./scheduled_jobs_service.js";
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

const { override } = vi.hoisted(() => ({
  override: { finalize: undefined as (() => Promise<string[]>) | undefined },
}));

// 失敗の扱いを確かめるときだけ、帳簿のジョブの結果を差し替える
vi.mock("./dayduty_finalize_service.js", async (importOriginal) => {
  const actual =
    await importOriginal<typeof import("./dayduty_finalize_service.js")>();
  return {
    ...actual,
    finalizeAllDayduty: (now: DateTime) =>
      override.finalize?.() ?? actual.finalizeAllDayduty(now),
  };
});

const GROUP_ID = "test_group_scheduled";
const group = firestore.collection("groups").doc(GROUP_ID);

const at = (iso: string) => {
  const date = DateTime.fromISO(iso);
  if (!date.isValid) throw new Error(`無効な日付です: ${iso}`);
  return date;
};

const deleteAll = async (query: FirebaseFirestore.Query) => {
  for (const doc of (await query.get()).docs) await doc.ref.delete();
};

describe("runScheduledJob", () => {
  beforeEach(async () => {
    vi.mocked(fetchSecret).mockResolvedValue("token");
    postMessage.mockResolvedValue({ ok: true });
    await group.set({ name: "Test Group" });
    await firestore.collection("classmates").doc("scheduled_A").set({
      group_id: GROUP_ID,
      role: "student",
      stuNo: 1,
      name: "A",
    });
    await firestore.collection("member_links").doc("slack_scheduled_A").set({
      group_id: GROUP_ID,
      member_id: "scheduled_A",
      provider: "slack",
      external_id: "slack_A",
    });
  });

  afterEach(async () => {
    override.finalize = undefined;
    await group.delete();
    await firestore.collection("classmates").doc("scheduled_A").delete();
    await firestore
      .collection("member_links")
      .doc("slack_scheduled_A")
      .delete();
    // ほかのテストが残したグループにも書くので、すべてのグループから消す
    await deleteAll(firestore.collectionGroup("dayduty_days"));
    await deleteAll(firestore.collectionGroup("dayduty_members"));
    await deleteAll(firestore.collectionGroup("notifications"));
  });

  it("前日までの帳簿を書くこと", async () => {
    // 日本時間では 2026-12-02 の 7:00
    const ok = await runScheduledJob(
      "dayduty-finalize",
      at("2026-12-01T22:00:00Z"),
    );

    expect(ok).toBe(true);
    expect((await group.collection("dayduty_days").get()).size).toBe(1);
  });

  it("何度動かしても、帳簿は1日分だけ書くこと", async () => {
    for (let i = 0; i < 3; i++) {
      expect(
        await runScheduledJob("dayduty-finalize", at("2026-12-01T22:00:00Z")),
      ).toBe(true);
    }

    expect((await group.collection("dayduty_days").get()).size).toBe(1);
  });

  it("帳簿を書けないグループがあると、失敗を返すこと", async () => {
    override.finalize = () => Promise.resolve([GROUP_ID]);

    const ok = await runScheduledJob(
      "dayduty-finalize",
      at("2026-12-01T22:00:00Z"),
    );

    expect(ok).toBe(false);
  });

  it("ジョブが例外で止まると、失敗を返すこと", async () => {
    override.finalize = () => Promise.reject(new Error("firestore error"));

    const ok = await runScheduledJob(
      "dayduty-finalize",
      at("2026-12-01T22:00:00Z"),
    );

    expect(ok).toBe(false);
  });

  it("ないジョブの名前は例外にすること", async () => {
    await expect(
      runScheduledJob("unknown", at("2026-12-01T22:00:00Z")),
    ).rejects.toThrow(UnknownScheduledJobError);
    await expect(
      runScheduledJob("constructor", at("2026-12-01T22:00:00Z")),
    ).rejects.toThrow(UnknownScheduledJobError);
    await expect(
      runScheduledJob(undefined, at("2026-12-01T22:00:00Z")),
    ).rejects.toThrow(UnknownScheduledJobError);
  });

  it("日直を知らせるジョブは、何度動かしても1回だけ知らせること", async () => {
    // 帳簿のないグループは今日から数えるので、今日を知らせる日にそろえる
    vi.useFakeTimers({ toFake: ["Date"] });
    vi.setSystemTime(new Date("2026-12-01T22:00:00Z"));
    onTestFinished(() => {
      vi.useRealTimers();
    });

    for (let i = 0; i < 3; i++) {
      expect(
        await runScheduledJob("dayduty-notify", at("2026-12-01T22:00:00Z")),
      ).toBe(true);
    }

    expect(postMessage.mock.calls.map(([args]) => args.channel)).toEqual([
      "slack_A",
    ]);
  });
});
