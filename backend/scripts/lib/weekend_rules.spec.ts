import { afterEach, beforeEach, describe, expect, it } from "vitest";

import { firestore } from "../../src/clients/firebase.js";
import { addWeekendRules } from "./weekend_rules.js";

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
  it("決まりの無いグループに、無効な状態で入れる", async () => {
    const targets = await addWeekendRules(firestore, { apply: true });

    expect(targets).toEqual([{ id: "g1", name: "1組", missing: true }]);
    expect(await rules("g1")).toEqual([weekend]);
  });

  it.each([
    ["RRULE:FREQ=WEEKLY;BYDAY=SA,SU"],
    ["RRULE:FREQ=WEEKLY;BYDAY=SU"],
    ["RRULE:FREQ=WEEKLY;BYDAY=FR,SA;UNTIL=20270319"],
  ])("すでに %s の決まりがあるグループには入れない", async (recurrence) => {
    await rulesOf("g1").add({ recurrence });

    const targets = await addWeekendRules(firestore, { apply: true });

    expect(targets).toEqual([{ id: "g1", name: "1組", missing: false }]);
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

    await addWeekendRules(firestore, { apply: true });

    const stored = await rules("g1");
    expect(stored).toHaveLength(2);
    expect(stored).toContainEqual(weekend);
  });

  it("流し直しても増やさない", async () => {
    await addWeekendRules(firestore, { apply: true });

    const targets = await addWeekendRules(firestore, { apply: true });

    expect(targets).toMatchObject([{ id: "g1", missing: false }]);
    expect(await rules("g1")).toHaveLength(1);
  });

  it("apply でなければ、対象を返すだけで書かない", async () => {
    const targets = await addWeekendRules(firestore, { apply: false });

    expect(targets).toEqual([{ id: "g1", name: "1組", missing: true }]);
    expect(await rules("g1")).toEqual([]);
  });
});
