import { afterEach, beforeEach, describe, expect, it } from "vitest";

import { firestore } from "../clients/firebase.js";
import { migrate } from "./20261224_fill_rule_enabled.js";

const clear = () => firestore.recursiveDelete(firestore.collection("groups"));

const everyWednesday = { recurrence: "RRULE:FREQ=WEEKLY;BYDAY=WE" };

const rule = (group: string, id: string) =>
  firestore.doc(`groups/${group}/dayduty_rules/${id}`);
const stored = async (group: string, id: string) =>
  (await rule(group, id).get()).data();

beforeEach(clear);
afterEach(clear);

describe("日直の決まりに、有効かどうかを書き込む", () => {
  it("項目の無い決まりを、どのグループのものも有効にする", async () => {
    await rule("g1", "r1").set(everyWednesday);
    await rule("g2", "r1").set({ ...everyWednesday, member: "s1" });

    const counts = await migrate({ firestore, apply: true });

    expect(counts).toEqual({ scanned: 2, matched: 2, written: 2 });
    expect(await stored("g1", "r1")).toEqual({
      ...everyWednesday,
      enabled: true,
    });
    expect(await stored("g2", "r1")).toEqual({
      ...everyWednesday,
      member: "s1",
      enabled: true,
    });
  });

  it("無効にした決まりは、無効のまま残す", async () => {
    await rule("g1", "r1").set({ ...everyWednesday, enabled: false });

    const counts = await migrate({ firestore, apply: true });

    expect(counts).toEqual({ scanned: 1, matched: 0, written: 0 });
    expect(await stored("g1", "r1")).toEqual({
      ...everyWednesday,
      enabled: false,
    });
  });

  it("apply でないときは、数えるだけで書かない", async () => {
    await rule("g1", "r1").set(everyWednesday);

    const counts = await migrate({ firestore, apply: false });

    expect(counts).toEqual({ scanned: 1, matched: 1, written: 0 });
    expect(await stored("g1", "r1")).toEqual(everyWednesday);
  });
});
