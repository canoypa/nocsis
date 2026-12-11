import { afterEach, beforeEach, describe, expect, it } from "vitest";

import { firestore } from "../clients/firebase.js";
import { migrate } from "./20261211_slack_member_links.js";

const clear = async () => {
  for (const name of ["classmates", "member_links"]) {
    const snapshot = await firestore.collection(name).get();
    await Promise.all(snapshot.docs.map((doc) => doc.ref.delete()));
  }
};

beforeEach(clear);
afterEach(clear);

const seedMember = (id: string, data: Record<string, unknown>) =>
  firestore.doc(`classmates/${id}`).set({ group_id: "g1", ...data });

const seedLink = (memberId: string, externalId: string) =>
  firestore.doc(`member_links/slack_${memberId}`).set({
    group_id: "g1",
    member_id: memberId,
    provider: "slack",
    external_id: externalId,
  });

const legacyIds = async () =>
  Object.fromEntries(
    (await firestore.collection("classmates").get()).docs.map((doc) => [
      doc.id,
      doc.get("slackUserId") as unknown,
    ]),
  );

const links = async () =>
  Object.fromEntries(
    (await firestore.collection("member_links").get()).docs.map((doc) => [
      doc.id,
      doc.data(),
    ]),
  );

describe("Slack の ID を member_links に移す", () => {
  it("生徒と先生の Slack の ID を member_links に移し、classmates から消す", async () => {
    await seedMember("s1", {
      role: "student",
      stuNo: 1,
      name: "生徒",
      slackUserId: "U01",
    });
    await seedMember("t1", {
      group_id: "g2",
      role: "teacher",
      name: "先生",
      slackUserId: "UT",
    });

    const counts = await migrate({ firestore, apply: true });

    expect(counts).toMatchObject({ scanned: 2, matched: 2, moved: 2 });
    expect(await legacyIds()).toEqual({ s1: undefined, t1: undefined });
    expect(await links()).toEqual({
      slack_s1: {
        group_id: "g1",
        member_id: "s1",
        provider: "slack",
        external_id: "U01",
      },
      slack_t1: {
        group_id: "g2",
        member_id: "t1",
        provider: "slack",
        external_id: "UT",
      },
    });
  });

  it("空文字は移さずに消す", async () => {
    await seedMember("s1", { role: "student", stuNo: 1, slackUserId: "" });

    const counts = await migrate({ firestore, apply: true });

    expect(counts).toMatchObject({ matched: 1, moved: 0, dropped: 1 });
    expect(await legacyIds()).toEqual({ s1: undefined });
    expect(await links()).toEqual({});
  });

  it("member_links に結びつけがある人は、それを残して古い値を消す", async () => {
    await seedMember("s1", { role: "student", stuNo: 1, slackUserId: "U0OLD" });
    await seedLink("s1", "U0NEW");

    const counts = await migrate({ firestore, apply: true });

    expect(counts).toMatchObject({ moved: 0, superseded: 1 });
    expect(await legacyIds()).toEqual({ s1: undefined });
    expect((await links()).slack_s1).toMatchObject({ external_id: "U0NEW" });
  });

  it("抜けた生徒には結びつけを作らずに消す", async () => {
    await seedMember("s1", {
      role: "student",
      left_date: "2026-03-31",
      slackUserId: "U01",
    });

    const counts = await migrate({ firestore, apply: true });

    expect(counts).toMatchObject({ moved: 0, dropped: 1 });
    expect(await legacyIds()).toEqual({ s1: undefined });
    expect(await links()).toEqual({});
  });

  it("グループの無い行は触らずに数える", async () => {
    await firestore
      .doc("classmates/s1")
      .set({ role: "student", stuNo: 1, slackUserId: "U01" });

    const counts = await migrate({ firestore, apply: true });

    expect(counts).toMatchObject({ moved: 0, invalid: 1 });
    expect(await legacyIds()).toEqual({ s1: "U01" });
    expect(await links()).toEqual({});
  });

  it("流し直しても変えない", async () => {
    await seedMember("s1", { role: "student", stuNo: 1, slackUserId: "U01" });
    await migrate({ firestore, apply: true });
    const before = await links();

    const counts = await migrate({ firestore, apply: true });

    expect(counts).toMatchObject({ matched: 0, moved: 0 });
    expect(await links()).toEqual(before);
  });

  it("ドライランでは書かない", async () => {
    await seedMember("s1", { role: "student", stuNo: 1, slackUserId: "U01" });

    const counts = await migrate({ firestore, apply: false });

    expect(counts).toMatchObject({ matched: 1, moved: 1 });
    expect(await legacyIds()).toEqual({ s1: "U01" });
    expect(await links()).toEqual({});
  });
});
