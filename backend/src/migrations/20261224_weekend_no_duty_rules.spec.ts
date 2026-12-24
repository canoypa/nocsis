import { afterEach, beforeEach, describe, expect, it } from "vitest";

import { firestore } from "../clients/firebase.js";
import { migrate } from "./20261224_weekend_no_duty_rules.js";

const clear = () => firestore.recursiveDelete(firestore.collection("groups"));

const rulesOf = (id: string) =>
  firestore.collection(`groups/${id}/dayduty_rules`);
const rules = async (id: string) =>
  (await rulesOf(id).get()).docs.map((doc) => doc.data());

const weekend = {
  recurrence: "RRULE:FREQ=WEEKLY;BYDAY=SA,SU",
  enabled: false,
};

beforeEach(async () => {
  await clear();
  await firestore.doc("groups/g1").set({ name: "1組" });
});
afterEach(clear);

describe("土日の日直のない日を入れる", () => {
  it("決まりの無いグループに、使わない状態で入れる", async () => {
    const counts = await migrate({ firestore, apply: true });

    expect(counts).toEqual({ scanned: 1, matched: 1, written: 1 });
    expect(await rules("g1")).toEqual([weekend]);
  });

  it.each([
    ["RRULE:FREQ=WEEKLY;BYDAY=SA,SU"],
    ["RRULE:FREQ=WEEKLY;BYDAY=SU"],
    ["RRULE:FREQ=WEEKLY;BYDAY=FR,SA;UNTIL=20270319"],
  ])("すでに %s の決まりがあるグループには入れない", async (recurrence) => {
    await rulesOf("g1").add({ recurrence });

    const counts = await migrate({ firestore, apply: true });

    expect(counts).toEqual({ scanned: 1, matched: 0, written: 0 });
    expect(await rules("g1")).toEqual([{ recurrence }]);
  });

  it.each([
    ["生徒ごとの除外日", { member: "s1", recurrence: weekend.recurrence }],
    ["毎月の決まり", { recurrence: "RRULE:FREQ=MONTHLY;BYDAY=2SA" }],
    [
      "一度だけの決まり",
      { start: { date: "2026-12-26" }, end: { date: "2026-12-28" } },
    ],
  ])("%sが土日に当たっていても入れる", async (_, rule) => {
    await rulesOf("g1").add(rule);

    await migrate({ firestore, apply: true });

    const stored = await rules("g1");
    expect(stored).toHaveLength(2);
    expect(stored).toContainEqual(weekend);
  });

  it("流し直しても増やさない", async () => {
    await migrate({ firestore, apply: true });

    const counts = await migrate({ firestore, apply: true });

    expect(counts).toMatchObject({ matched: 0, written: 0 });
    expect(await rules("g1")).toHaveLength(1);
  });

  it("ドライランでは書かずに数える", async () => {
    const counts = await migrate({ firestore, apply: false });

    expect(counts).toEqual({ scanned: 1, matched: 1, written: 0 });
    expect(await rules("g1")).toEqual([]);
  });
});
