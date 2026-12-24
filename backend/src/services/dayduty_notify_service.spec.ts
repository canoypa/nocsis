import { DateTime } from "luxon";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { firestore } from "../clients/firebase.js";
import { notifyAllDayduty, notifyDayduty } from "./dayduty_notify_service.js";
import { readIntegrationToken } from "./token_vault_service.js";

const { postMessage } = vi.hoisted(() => ({ postMessage: vi.fn() }));

// Slack は外のサービス。トークンの復号に要る鍵も外 (Secret Manager) にあるので、
// 画面で登録したトークンを読むところを差し替える
vi.mock("@slack/web-api", () => ({
  WebClient: class {
    chat: { postMessage: (args: unknown) => unknown };
    constructor(token: string) {
      this.chat = { postMessage: (args) => postMessage(token, args) };
    }
  },
}));
vi.mock("./token_vault_service.js", () => ({
  readIntegrationToken: vi.fn(),
}));

const GROUP_ID = "test_group_notify";
const OTHER_GROUP_ID = "test_group_notify_other";
const group = firestore.collection("groups").doc(GROUP_ID);
const otherGroup = firestore.collection("groups").doc(OTHER_GROUP_ID);

const addClassmate = async (
  id: string,
  groupId: string,
  fields: { role: "student"; stuNo: number } | { role: "teacher" },
) => {
  await firestore
    .collection("classmates")
    .doc(id)
    .set({ group_id: groupId, name: id, ...fields });
  await firestore
    .collection("member_links")
    .doc(`slack_${id}`)
    .set({
      group_id: groupId,
      member_id: id,
      provider: "slack",
      external_id: `slack_${id}`,
    });
};

const jst = (iso: string) => {
  const date = DateTime.fromISO(iso, { zone: "Asia/Tokyo" });
  if (!date.isValid) throw new Error(`無効な日付です: ${iso}`);
  return date;
};

const message = (token: string, channel: string, text: string) => [
  token,
  {
    channel,
    text,
    icon_emoji: ":bust_in_silhouette:",
    username: "今日の日直",
  },
];

const result = group.collection("notification_results").doc("dayduty");

/** @slack/web-api が Slack の失敗を伝える形 */
const slackError = (error: string) =>
  Object.assign(new Error(error), { data: { ok: false, error } });

describe("日直の通知", () => {
  beforeEach(async () => {
    vi.mocked(readIntegrationToken).mockImplementation(
      async (groupId) => `token:${groupId}`,
    );
    postMessage.mockResolvedValue({ ok: true });

    await group.set({ name: "Test Group" });
    await addClassmate("notify_A", GROUP_ID, { role: "student", stuNo: 1 });
    await addClassmate("notify_B", GROUP_ID, { role: "student", stuNo: 2 });
    // 2025-01-01 は A が務めたので、2025-01-02 は B
    await group
      .collection("dayduty_days")
      .doc("2025-01-01")
      .set({
        date: "2025-01-01",
        members: ["notify_A"],
        turns: { notify_A: 1, notify_B: 0 },
      });
    await group.collection("dayduty_members").doc("notify_A").set({ turns: 1 });
    await group.collection("dayduty_members").doc("notify_B").set({ turns: 0 });
    await addClassmate("notify_T", GROUP_ID, { role: "teacher" });

    await otherGroup.set({ name: "Other Group" });
    await otherGroup
      .collection("dayduty_days")
      .doc("2024-12-31")
      .set({
        date: "2024-12-31",
        members: ["notify_X"],
        turns: { notify_X: 1 },
      });
    await otherGroup
      .collection("dayduty_members")
      .doc("notify_X")
      .set({ turns: 1 });
    await addClassmate("notify_X", OTHER_GROUP_ID, {
      role: "student",
      stuNo: 1,
    });
  });

  afterEach(async () => {
    vi.mocked(readIntegrationToken).mockReset();
    postMessage.mockReset();
    for (const ref of [group, otherGroup]) {
      for (const name of ["dayduty_rules", "dayduty_days", "dayduty_members"]) {
        const docs = await ref.collection(name).get();
        for (const doc of docs.docs) await doc.ref.delete();
      }
      await ref.collection("notifications").doc("dayduty").delete();
      await ref.collection("notification_results").doc("dayduty").delete();
      await ref.delete();
    }
    for (const id of ["notify_A", "notify_B", "notify_T", "notify_X"]) {
      await firestore.collection("classmates").doc(id).delete();
      await firestore.collection("member_links").doc(`slack_${id}`).delete();
    }
  });

  describe("notifyDayduty", () => {
    it("その日の日直と先生に、グループの Slack で送ること", async () => {
      await notifyDayduty(GROUP_ID, jst("2025-01-02"));

      const token = `token:${GROUP_ID}`;
      expect(postMessage.mock.calls).toEqual([
        message(token, "slack_notify_B", "今日の日直は、notify_Bさんです。"),
        message(token, "slack_notify_T", "今日の日直は、notify_Bさんです。"),
      ]);
    });

    it("日直と先生が同じ Slack の人なら、1回だけ送ること", async () => {
      await firestore.collection("member_links").doc("slack_notify_B").set({
        group_id: GROUP_ID,
        member_id: "notify_B",
        provider: "slack",
        external_id: "slack_notify_T",
      });

      await notifyDayduty(GROUP_ID, jst("2025-01-02"));

      expect(postMessage.mock.calls.map(([, args]) => args.channel)).toEqual([
        "slack_notify_T",
      ]);
    });

    it("同じ日に、送った Slack の人へ別のメンバーが結びついても、もう送らないこと", async () => {
      await firestore.collection("member_links").doc("slack_notify_T").delete();
      await notifyDayduty(GROUP_ID, jst("2025-01-02"));
      // 先生に、日直と同じ Slack の人を結びつける
      await firestore.collection("member_links").doc("slack_notify_T").set({
        group_id: GROUP_ID,
        member_id: "notify_T",
        provider: "slack",
        external_id: "slack_notify_B",
      });

      await notifyDayduty(GROUP_ID, jst("2025-01-02"));

      expect(postMessage.mock.calls.map(([, args]) => args.channel)).toEqual([
        "slack_notify_B",
      ]);
    });

    it("送れない宛先があっても、ほかの宛先には送ってから失敗すること", async () => {
      postMessage.mockImplementation(async (_token: string, args) => {
        if (args.channel === "slack_notify_B") throw new Error("slack error");
        return { ok: true };
      });

      await expect(
        notifyDayduty(GROUP_ID, jst("2025-01-02")),
      ).rejects.toThrow();

      expect(postMessage.mock.calls.map(([, args]) => args.channel)).toEqual([
        "slack_notify_B",
        "slack_notify_T",
      ]);
    });

    it("送れたことを、送った日とともに記録すること", async () => {
      await notifyDayduty(GROUP_ID, jst("2025-01-02"));

      expect((await result.get()).data()).toEqual({
        date: "2025-01-02",
        failed: false,
      });
    });

    it("DM を送れなかった相手と理由を記録すること", async () => {
      postMessage.mockImplementation(async (_token: string, args) => {
        if (args.channel === "slack_notify_B")
          throw slackError("user_not_found");
        return { ok: true };
      });

      await expect(
        notifyDayduty(GROUP_ID, jst("2025-01-02")),
      ).rejects.toThrow();

      expect((await result.get()).data()).toEqual({
        date: "2025-01-02",
        failed: true,
        reason: "cannot_dm",
        failed_member_ids: ["notify_B"],
      });
    });

    it("相手ごとに送れなかった理由が違えば、理由を unknown として記録すること", async () => {
      postMessage.mockImplementation(async (_token: string, args) => {
        throw slackError(
          args.channel === "slack_notify_B" ? "user_not_found" : "ratelimited",
        );
      });

      await expect(
        notifyDayduty(GROUP_ID, jst("2025-01-02")),
      ).rejects.toThrow();

      const recorded = (await result.get()).data();
      expect(recorded?.reason).toBe("unknown");
      expect(recorded?.failed_member_ids).toEqual(
        expect.arrayContaining(["notify_B", "notify_T"]),
      );
    });

    it("送れなかった相手に送り直して届いたら、送れた記録に替えること", async () => {
      postMessage.mockImplementationOnce(async () => {
        throw slackError("user_not_found");
      });
      await expect(
        notifyDayduty(GROUP_ID, jst("2025-01-02")),
      ).rejects.toThrow();

      await notifyDayduty(GROUP_ID, jst("2025-01-02"));

      expect((await result.get()).get("failed")).toBe(false);
    });

    it("一部の相手にだけ送り直したときは、送り直さなかった相手の失敗を残すこと", async () => {
      postMessage.mockRejectedValue(slackError("user_not_found"));
      await expect(
        notifyDayduty(GROUP_ID, jst("2025-01-02")),
      ).rejects.toThrow();
      // 同時に動いた別の実行が、T にだけ送り直して届いたことにする
      await group
        .collection("notifications")
        .doc("dayduty")
        .update({ sent: ["notify_B"] });
      postMessage.mockResolvedValue({ ok: true });

      await notifyDayduty(GROUP_ID, jst("2025-01-02"));

      expect((await result.get()).data()).toEqual({
        date: "2025-01-02",
        failed: true,
        reason: "cannot_dm",
        failed_member_ids: ["notify_B"],
      });
    });

    it("Slack app の Messages tab が止まっていても、DM を送れないとして記録すること", async () => {
      postMessage.mockRejectedValue(slackError("messages_tab_disabled"));

      await expect(
        notifyDayduty(GROUP_ID, jst("2025-01-02")),
      ).rejects.toThrow();

      expect((await result.get()).get("reason")).toBe("cannot_dm");
    });

    it("もう全員に送ってあれば、前の結果を残すこと", async () => {
      await notifyDayduty(GROUP_ID, jst("2025-01-02"));
      await result.update({ date: "2025-01-01" });

      await notifyDayduty(GROUP_ID, jst("2025-01-02"));

      expect((await result.get()).get("date")).toBe("2025-01-01");
    });

    it("Slack の ID がない先生は、宛先から外すこと", async () => {
      await firestore.collection("member_links").doc("slack_notify_T").delete();

      await notifyDayduty(GROUP_ID, jst("2025-01-02"));

      expect(postMessage.mock.calls.map(([, args]) => args.channel)).toEqual([
        "slack_notify_B",
      ]);
    });

    it("その日の日直がいなければ、送らないこと", async () => {
      // どの生徒も、どの曜日にも選ばれない
      for (const member of ["notify_A", "notify_B"]) {
        await group
          .collection("dayduty_rules")
          .add({ enabled: true, member, recurrence: "RRULE:FREQ=DAILY" });
      }

      await notifyDayduty(GROUP_ID, jst("2025-01-02"));

      expect(postMessage).not.toHaveBeenCalled();
    });
  });

  describe("notifyAllDayduty", () => {
    const channels = () =>
      postMessage.mock.calls.map(([, args]) => args.channel as string);

    it("日本時間の今日の日直を知らせること", async () => {
      // 日本時間では 2025-01-02 の 7:30
      await notifyAllDayduty(jst("2025-01-01T22:30:00Z"));

      expect(channels()).toEqual(
        expect.arrayContaining(["slack_notify_B", "slack_notify_T"]),
      );
      expect(channels()).not.toContain("slack_notify_A");
    });

    it("同じ日に何度動いても、1回だけ送ること", async () => {
      await Promise.all([
        notifyAllDayduty(jst("2025-01-01T22:30:00Z")),
        notifyAllDayduty(jst("2025-01-01T22:30:00Z")),
      ]);
      await notifyAllDayduty(jst("2025-01-02T03:00:00Z"));

      expect(channels().toSorted()).toEqual([
        "slack_notify_B",
        "slack_notify_T",
        "slack_notify_X",
      ]);
    });

    it("誰にも届かなかったグループには、次に動いたときに送り直すこと", async () => {
      postMessage.mockRejectedValueOnce(new Error("slack error"));
      postMessage.mockRejectedValueOnce(new Error("slack error"));
      postMessage.mockRejectedValueOnce(new Error("slack error"));

      const failed = await notifyAllDayduty(jst("2025-01-01T22:30:00Z"));
      postMessage.mockClear();
      await notifyAllDayduty(jst("2025-01-01T23:30:00Z"));

      expect(failed).toEqual(
        expect.arrayContaining([GROUP_ID, OTHER_GROUP_ID]),
      );
      expect(channels().toSorted()).toEqual([
        "slack_notify_B",
        "slack_notify_T",
        "slack_notify_X",
      ]);
    });

    it("届かなかった宛先にだけ、次に動いたときに送り直すこと", async () => {
      postMessage.mockImplementation(async (_token: string, args) => {
        if (args.channel === "slack_notify_B") throw new Error("slack error");
        return { ok: true };
      });

      const failed = await notifyAllDayduty(jst("2025-01-01T22:30:00Z"));
      postMessage.mockReset();
      postMessage.mockResolvedValue({ ok: true });
      await notifyAllDayduty(jst("2025-01-01T23:30:00Z"));

      expect(failed).toContain(GROUP_ID);
      expect(channels()).toEqual(["slack_notify_B"]);
    });

    it("次の日は、また送ること", async () => {
      await notifyAllDayduty(jst("2025-01-01T22:30:00Z"));
      postMessage.mockClear();
      // 日本時間では 2025-01-03 の 7:30。3日目なので A
      await notifyAllDayduty(jst("2025-01-02T22:30:00Z"));

      expect(channels().toSorted()).toEqual([
        "slack_notify_A",
        "slack_notify_T",
        "slack_notify_X",
      ]);
    });

    it("通知を止めたグループには送らないこと", async () => {
      await group.update({ dayduty_notification_enabled: false });

      await notifyAllDayduty(jst("2025-01-01T22:30:00Z"));

      expect(channels()).not.toContain("slack_notify_B");
      expect(channels()).toContain("slack_notify_X");
    });

    it("生徒のいないグループには、送らないこと", async () => {
      for (const id of ["notify_A", "notify_B"]) {
        await firestore.collection("classmates").doc(id).delete();
      }

      const failed = await notifyAllDayduty(jst("2025-01-01T22:30:00Z"));

      expect(failed).not.toContain(GROUP_ID);
      expect(channels()).not.toContain("slack_notify_B");
      expect(channels()).toContain("slack_notify_X");
    });

    it("Slack のトークンがないグループは、失敗に数えずに飛ばすこと", async () => {
      vi.mocked(readIntegrationToken).mockImplementation(async (groupId) =>
        groupId === GROUP_ID ? undefined : `token:${groupId}`,
      );

      const failed = await notifyAllDayduty(jst("2025-01-01T22:30:00Z"));

      expect(failed).not.toContain(GROUP_ID);
      expect(channels()).toContain("slack_notify_X");
    });

    it("送れなかったグループを返し、ほかのグループには送ること", async () => {
      postMessage.mockImplementation(async (token: string) => {
        if (token === `token:${GROUP_ID}`) throw new Error("slack error");
        return { ok: true };
      });

      const failed = await notifyAllDayduty(jst("2025-01-01T22:30:00Z"));

      expect(failed).toContain(GROUP_ID);
      expect(failed).not.toContain(OTHER_GROUP_ID);
      expect(channels()).toContain("slack_notify_X");
    });
  });
});
