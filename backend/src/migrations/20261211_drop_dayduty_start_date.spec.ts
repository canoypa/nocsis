import { afterEach, beforeEach, describe, expect, it } from "vitest";

import { firestore } from "../clients/firebase.js";
import { migrate } from "./20261211_drop_dayduty_start_date.js";

const clear = async () => {
  const snapshot = await firestore.collection("groups").get();
  await Promise.all(snapshot.docs.map((doc) => doc.ref.delete()));
};

beforeEach(clear);
afterEach(clear);

const group = async (id: string) =>
  (await firestore.doc(`groups/${id}`).get()).data();

describe("日直の開始日を消す", () => {
  it("開始日を持つグループから、開始日だけを消す", async () => {
    await firestore
      .doc("groups/g1")
      .set({ name: "1組", dayduty_start_date: "2025-04-07" });
    await firestore.doc("groups/g2").set({ name: "2組" });

    const counts = await migrate({ firestore, apply: true });

    expect(counts).toMatchObject({ scanned: 2, matched: 1, written: 1 });
    expect(await group("g1")).toEqual({ name: "1組" });
    expect(await group("g2")).toEqual({ name: "2組" });
  });

  it("流し直しても変えない", async () => {
    await firestore
      .doc("groups/g1")
      .set({ name: "1組", dayduty_start_date: "2025-04-07" });
    await migrate({ firestore, apply: true });

    const counts = await migrate({ firestore, apply: true });

    expect(counts).toMatchObject({ matched: 0 });
    expect(await group("g1")).toEqual({ name: "1組" });
  });

  it("ドライランでは書かずに数える", async () => {
    await firestore
      .doc("groups/g1")
      .set({ name: "1組", dayduty_start_date: "2025-04-07" });

    const counts = await migrate({ firestore, apply: false });

    expect(counts).toMatchObject({ matched: 1, written: 0 });
    expect(await group("g1")).toEqual({
      name: "1組",
      dayduty_start_date: "2025-04-07",
    });
  });
});
