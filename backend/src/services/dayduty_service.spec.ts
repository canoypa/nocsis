import { beforeEach, describe, expect, it, vi } from "vitest";

import { firestore } from "../clients/firebase.js";
import {
  addDayduty,
  DaydutyMemberMismatchError,
  DaydutyNotEditableError,
  DaydutyNotNoDutyDayError,
  DaydutyRecordNotFoundError,
  DaydutySwapBlockedError,
  deleteDaydutyRecord,
  getDayduty,
  getDaydutyDetails,
  GroupNotFoundError,
  skipDayduty,
  swapDayduty,
} from "./dayduty_service.js";

const GROUP_ID = "test_group_1";
const group = firestore.collection("groups").doc(GROUP_ID);

const deleteCollection = async (ref: FirebaseFirestore.Query) => {
  const snapshot = await ref.get();
  const batch = firestore.batch();
  for (const doc of snapshot.docs) batch.delete(doc.ref);
  await batch.commit();
};

const namesOf = (days: Awaited<ReturnType<typeof getDayduty>>) =>
  days.map((day) => day.members.map((m) => m.name).join(""));

describe("getDayduty", () => {
  beforeEach(async () => {
    await group.set({ name: "Test Group" });

    // 出席番号順に並べるのを確かめるため、順不同で入れる
    for (const [stuNo, name] of [
      [3, "C"],
      [1, "A"],
      [4, "D"],
      [2, "B"],
    ] as const) {
      await firestore.collection("classmates").doc(name).set({
        group_id: GROUP_ID,
        role: "student",
        stuNo,
        name,
      });
    }
    await firestore.collection("classmates").doc("T").set({
      group_id: GROUP_ID,
      role: "teacher",
      stuNo: 99,
      name: "T",
    });

    return async () => {
      await group.delete();
      await deleteCollection(
        firestore.collection("classmates").where("group_id", "==", GROUP_ID),
      );
      for (const sub of [
        "dayduty_days",
        "dayduty_members",
        "dayduty_records",
        "dayduty_rules",
      ]) {
        await deleteCollection(group.collection(sub));
      }
    };
  });

  describe("帳簿がない場合", () => {
    beforeEach(() => {
      vi.useFakeTimers({ toFake: ["Date"] });
      // 日本時間では 2025-01-01 の 8:00
      vi.setSystemTime(new Date("2024-12-31T23:00:00Z"));
      return () => {
        vi.useRealTimers();
      };
    });

    it("今日から全員 0 回で、出席番号順に数えること", async () => {
      const days = await getDayduty(GROUP_ID, "2025-01-03", "2025-01-06");

      expect(namesOf(days)).toEqual(["C", "D", "A", "B"]);
    });

    it("今日より前の日は、日直なしで返されること", async () => {
      const days = await getDayduty(GROUP_ID, "2024-12-31", "2025-01-01");

      expect(namesOf(days)).toEqual(["", "A"]);
    });

    it("抜けた人を除いて数えること", async () => {
      await firestore
        .collection("classmates")
        .doc("B")
        .update({ left_date: "2025-01-02" });

      const days = await getDayduty(GROUP_ID, "2025-01-01", "2025-01-04");

      expect(namesOf(days)).toEqual(["A", "C", "D", "A"]);
    });

    it("グループがなければ、ないことを知らせること", async () => {
      await group.delete();

      await expect(
        getDayduty(GROUP_ID, "2025-01-01", "2025-01-01"),
      ).rejects.toThrow(GroupNotFoundError);
    });

    it("生徒がいなければ、日直なしで返されること", async () => {
      await deleteCollection(
        firestore.collection("classmates").where("group_id", "==", GROUP_ID),
      );

      const days = await getDayduty(GROUP_ID, "2025-01-01", "2025-01-01");

      expect(days).toEqual([{ date: "2025-01-01", members: [] }]);
    });
  });

  describe("帳簿がある場合", () => {
    beforeEach(async () => {
      // 12/1 に A、12/2 に B が務めた
      await group
        .collection("dayduty_days")
        .doc("2026-12-01")
        .set({ date: "2026-12-01", members: ["A"], turns: { A: 1 } });
      await group
        .collection("dayduty_days")
        .doc("2026-12-02")
        .set({ date: "2026-12-02", members: ["B"], turns: { B: 1 } });
      for (const [id, turns] of [
        ["A", 1],
        ["B", 1],
        ["C", 0],
        ["D", 0],
      ] as const) {
        await group.collection("dayduty_members").doc(id).set({ turns });
      }
    });

    it("確定した日は書いてあるとおりに、その先は続きから返されること", async () => {
      const days = await getDayduty(GROUP_ID, "2026-12-01", "2026-12-05");

      expect(namesOf(days)).toEqual(["A", "B", "C", "D", "A"]);
    });

    it("確定した日は、名簿が変わっても変わらないこと", async () => {
      await firestore.collection("classmates").doc("A").update({ stuNo: 5 });

      const days = await getDayduty(GROUP_ID, "2026-12-01", "2026-12-02");

      expect(namesOf(days)).toEqual(["A", "B"]);
    });

    it("最初の帳簿より前の日は、日直なしで返されること", async () => {
      const days = await getDayduty(GROUP_ID, "2026-11-29", "2026-12-01");

      expect(namesOf(days)).toEqual(["", "", "A"]);
    });

    it("名簿から消えた人は、確定した日にも出さないこと", async () => {
      await firestore.collection("classmates").doc("A").delete();

      const days = await getDayduty(GROUP_ID, "2026-12-01", "2026-12-01");

      expect(days).toEqual([{ date: "2026-12-01", members: [] }]);
    });

    it("抜けた人は、確定した日にも出さないこと", async () => {
      await firestore
        .collection("classmates")
        .doc("A")
        .update({ left_date: "2026-11-30" });

      const days = await getDayduty(GROUP_ID, "2026-12-01", "2026-12-01");

      expect(days).toEqual([{ date: "2026-12-01", members: [] }]);
    });

    it("先生が飛ばした番は、なくなること", async () => {
      await group.collection("dayduty_records").add({
        created_by: "teacher",
        created_at: new Date(),
        ops: [{ date: "2026-12-03", kind: "skip", member: "C", turn: 0 }],
      });

      const days = await getDayduty(GROUP_ID, "2026-12-03", "2026-12-05");

      expect(namesOf(days)).toEqual(["D", "A", "B"]);
    });

    it("選ばれない日に回ってきた番は、なくなること", async () => {
      // 2026-12-03 は木曜
      await group
        .collection("dayduty_rules")
        .add({
          enabled: true,
          member: "C",
          recurrence: "RRULE:FREQ=WEEKLY;BYDAY=TH",
        });

      const days = await getDayduty(GROUP_ID, "2026-12-03", "2026-12-05");

      expect(namesOf(days)).toEqual(["D", "A", "B"]);
    });

    it("読んでも何も書かないこと", async () => {
      const snapshot = async () =>
        Promise.all(
          ["dayduty_days", "dayduty_members"].map(async (sub) =>
            (await group.collection(sub).get()).docs.map((doc) => [
              doc.id,
              doc.data(),
            ]),
          ),
        );
      const before = await snapshot();

      await getDayduty(GROUP_ID, "2026-12-01", "2026-12-10");

      expect(await snapshot()).toEqual(before);
    });
  });

  describe("先生が変える場合", () => {
    beforeEach(() => {
      vi.useFakeTimers({ toFake: ["Date"] });
      // 日本時間では 2025-01-01 の 8:00。帳簿がないので、今日から A、B、C、D の順
      vi.setSystemTime(new Date("2024-12-31T23:00:00Z"));
      return () => {
        vi.useRealTimers();
      };
    });

    const skip = (date: string, member: string) =>
      skipDayduty(GROUP_ID, { date, member, createdBy: "teacher" });

    it("変えられる日の人には、スキップしたときと日直をしない日にしたときの、その日の日直が付くこと", async () => {
      const [day] = await getDaydutyDetails(
        GROUP_ID,
        "2025-01-02",
        "2025-01-02",
      );

      expect(day).toEqual({
        date: "2025-01-02",
        editable: true,
        members: [
          {
            id: "B",
            name: "B",
            if_skipped: { id: "C", name: "C" },
            if_unavailable: { id: "C", name: "C" },
          },
        ],
        events: [],
      });
    });

    it("今日より前の日には、変えるための情報が付かないこと", async () => {
      const [day] = await getDaydutyDetails(
        GROUP_ID,
        "2024-12-31",
        "2024-12-31",
      );

      expect(day).toEqual({
        date: "2024-12-31",
        editable: false,
        members: [],
        events: [],
      });
    });

    it("飛ばすと、その日の日直が次の人になり、変更と元の日直が付くこと", async () => {
      const id = await skip("2025-01-02", "B");

      const days = await getDaydutyDetails(
        GROUP_ID,
        "2025-01-02",
        "2025-01-05",
      );

      expect(days.map((d) => d.members.map((m) => m.id).join(""))).toEqual([
        "C",
        "D",
        "A",
        "B",
      ]);
      expect(days[0].events).toEqual([
        {
          kind: "skip",
          members: [{ id: "B", name: "B" }],
          result: { id: "C", name: "C" },
          record_id: id,
        },
      ]);
      // 前の日の変更で番がずれただけの日には、何も出さない
      expect(days[1].events).toEqual([]);
    });

    it("同じ日に続けて飛ばすと、スキップが番の順に並び、それぞれ次の人に回ること", async () => {
      const first = await skip("2025-01-02", "B");
      const id = await skip("2025-01-02", "C");

      const [day] = await getDaydutyDetails(
        GROUP_ID,
        "2025-01-02",
        "2025-01-02",
      );

      expect(day.members.map((m) => m.id)).toEqual(["D"]);
      expect(day.events).toEqual([
        {
          kind: "skip",
          members: [{ id: "B", name: "B" }],
          result: { id: "C", name: "C" },
          record_id: first,
        },
        {
          kind: "skip",
          members: [{ id: "C", name: "C" }],
          result: { id: "D", name: "D" },
          record_id: id,
        },
      ]);
    });

    it("スキップは日付でなくその番に効き、前の日が変わればその番と一緒にずれること", async () => {
      // 1/3 の C をスキップした後に 1/1 の A をスキップすると、C の番は 1/2 に来る
      await skip("2025-01-03", "C");
      await skip("2025-01-01", "A");

      const days = await getDaydutyDetails(
        GROUP_ID,
        "2025-01-01",
        "2025-01-04",
      );

      expect(days.map((d) => d.members.map((m) => m.id).join(""))).toEqual([
        "B",
        "D",
        "A",
        "B",
      ]);
      // C のスキップは、番が来た 1/2 に出る
      expect(days[1].events.map((e) => [e.kind, e.members[0].id])).toEqual([
        ["skip", "C"],
      ]);
      expect(days[2].events).toEqual([]);
    });

    it("後から別の変更を加えていても、先の変更を取り消せること", async () => {
      const first = await skip("2025-01-02", "B");
      // 1/2 をスキップした後の 1/3 は D
      await skip("2025-01-03", "D");

      await deleteDaydutyRecord(GROUP_ID, first);

      // B の番が戻り、D のスキップは D の番 (1/4) に効く
      const days = await getDayduty(GROUP_ID, "2025-01-02", "2025-01-04");
      expect(namesOf(days)).toEqual(["B", "C", "A"]);
    });

    it("ほかに入れる人がいない日に続けて飛ばすと、そのたびに次の番を使うこと", async () => {
      // 2025-01-02 は木曜。B のほかは選べない
      for (const member of ["A", "C", "D"]) {
        await group
          .collection("dayduty_rules")
          .add({
            enabled: true,
            member,
            recurrence: "RRULE:FREQ=WEEKLY;BYDAY=TH",
          });
      }
      const first = await skip("2025-01-02", "B");
      const second = await skip("2025-01-02", "B");

      const turnOf = async (id: string) =>
        (
          (await group.collection("dayduty_records").doc(id).get()).get(
            "ops",
          ) as { turn: number }[]
        )[0].turn;
      expect(await turnOf(second)).toBe((await turnOf(first)) + 1);
    });

    it("その日の日直でない人は飛ばせないこと", async () => {
      await expect(skip("2025-01-02", "C")).rejects.toThrow(
        DaydutyMemberMismatchError,
      );
    });

    it("今日より前の日は飛ばせないこと", async () => {
      await expect(skip("2024-12-31", "A")).rejects.toThrow(
        DaydutyNotEditableError,
      );
    });

    it("取り消すと、元の日直に戻ること", async () => {
      const id = await skip("2025-01-02", "B");

      await deleteDaydutyRecord(GROUP_ID, id);

      const days = await getDayduty(GROUP_ID, "2025-01-02", "2025-01-03");
      expect(namesOf(days)).toEqual(["B", "C"]);
    });

    it("スキップした番が過ぎた日にもう来ていれば、取り消せないこと", async () => {
      // 12/31 に A の 0 回目の番をスキップし、B が務めた
      await group
        .collection("dayduty_days")
        .doc("2024-12-31")
        .set({ date: "2024-12-31", members: ["B"], turns: { A: 1, B: 1 } });
      for (const [id, turns] of [
        ["A", 1],
        ["B", 1],
      ] as const) {
        await group.collection("dayduty_members").doc(id).set({ turns });
      }
      const ref = await group.collection("dayduty_records").add({
        created_by: "teacher",
        created_at: new Date(),
        ops: [{ date: "2024-12-31", kind: "skip", member: "A", turn: 0 }],
      });

      await expect(deleteDaydutyRecord(GROUP_ID, ref.id)).rejects.toThrow(
        DaydutyNotEditableError,
      );
    });

    const swap = (
      date: string,
      member: string,
      withDate: string,
      withMember: string,
    ) =>
      swapDayduty(GROUP_ID, {
        date,
        member,
        withDate,
        withMember,
        createdBy: "teacher",
      });

    it("入れ替えると2人の順番が入れ替わり、両方の日に変更が付くこと", async () => {
      const id = await swap("2025-01-02", "B", "2025-01-04", "D");

      const days = await getDaydutyDetails(
        GROUP_ID,
        "2025-01-01",
        "2025-01-04",
      );

      expect(days.map((d) => d.members.map((m) => m.id).join(""))).toEqual([
        "A",
        "D",
        "C",
        "B",
      ]);
      const swapped = {
        kind: "swap",
        members: [
          { id: "B", name: "B" },
          { id: "D", name: "D" },
        ],
        record_id: id,
      };
      expect(days[1].events).toEqual([
        { ...swapped, result: { id: "D", name: "D" } },
      ]);
      expect(days[3].events).toEqual([
        { ...swapped, result: { id: "B", name: "B" } },
      ]);
      expect(days[2].events).toEqual([]);
    });

    it("入れ替えた後に前の日をスキップすると、入れ替えた並びのまま繰り上がること", async () => {
      await swap("2025-01-02", "B", "2025-01-04", "D");
      await skip("2025-01-01", "A");

      const days = await getDayduty(GROUP_ID, "2025-01-01", "2025-01-04");
      expect(namesOf(days)).toEqual(["D", "C", "B", "A"]);
    });

    it("入れ替えを取り消すと、元の順番に戻ること", async () => {
      const id = await swap("2025-01-02", "B", "2025-01-04", "D");

      await deleteDaydutyRecord(GROUP_ID, id);

      const days = await getDayduty(GROUP_ID, "2025-01-01", "2025-01-04");
      expect(namesOf(days)).toEqual(["A", "B", "C", "D"]);
    });

    it("続けて入れ替えると、加えた順に効くこと", async () => {
      // B と C を入れ替え、続けて C の場所 (今は B) と D を入れ替える
      // 記録の ID の順は、加えた順の逆にする
      for (const [id, created, a, b] of [
        ["z", "2024-12-30T00:00:00Z", "B", "C"],
        ["a", "2024-12-30T01:00:00Z", "C", "D"],
      ] as const) {
        await group
          .collection("dayduty_records")
          .doc(id)
          .set({
            created_by: "teacher",
            created_at: new Date(created),
            ops: [
              {
                date: "2025-01-02",
                kind: "swap",
                a: { member: a, turn: 0 },
                b: { member: b, turn: 0 },
              },
            ],
          });
      }

      const days = await getDayduty(GROUP_ID, "2025-01-01", "2025-01-04");
      expect(namesOf(days)).toEqual(["A", "C", "D", "B"]);
    });

    it("その日の日直でない人とは入れ替えられないこと", async () => {
      await expect(swap("2025-01-02", "B", "2025-01-04", "C")).rejects.toThrow(
        DaydutyMemberMismatchError,
      );
    });

    it("入れ替えた先がその人の日直をしない日なら、入れ替えられないこと", async () => {
      // D は 1/2 (木) にできない
      await group
        .collection("dayduty_rules")
        .add({
          enabled: true,
          member: "D",
          recurrence: "RRULE:FREQ=WEEKLY;BYDAY=TH",
        });

      await expect(swap("2025-01-02", "B", "2025-01-04", "D")).rejects.toThrow(
        DaydutySwapBlockedError,
      );
    });

    it("スキップした番が、確定していない過ぎた日にもう来ていれば、取り消せないこと", async () => {
      // 1/1 は確定し、A が務めた
      await group
        .collection("dayduty_days")
        .doc("2025-01-01")
        .set({ date: "2025-01-01", members: ["A"], turns: { A: 1 } });
      for (const [id, turns] of [
        ["A", 1],
        ["B", 0],
        ["C", 0],
        ["D", 0],
      ] as const) {
        await group.collection("dayduty_members").doc(id).set({ turns });
      }
      const id = await skip("2025-01-02", "B");
      // 1/2 が過ぎた。1/2 の確定はまだ
      vi.setSystemTime(new Date("2025-01-02T23:00:00Z"));

      await expect(deleteDaydutyRecord(GROUP_ID, id)).rejects.toThrow(
        DaydutyNotEditableError,
      );
    });

    it("同じ日どうしや今日より前の日とは入れ替えられないこと", async () => {
      await expect(swap("2025-01-02", "B", "2025-01-02", "B")).rejects.toThrow(
        DaydutyNotEditableError,
      );
      await expect(swap("2025-01-02", "B", "2024-12-31", "A")).rejects.toThrow(
        DaydutyNotEditableError,
      );
    });

    it("日直のない日に日直を置くと、その日は続きの人が務め、取り消せること", async () => {
      // 1/4 (土)、1/5 (日) は日直のない日
      await group
        .collection("dayduty_rules")
        .add({ enabled: true, recurrence: "RRULE:FREQ=WEEKLY;BYDAY=SA,SU" });

      const id = await addDayduty(GROUP_ID, {
        date: "2025-01-04",
        createdBy: "teacher",
      });

      expect(
        namesOf(await getDayduty(GROUP_ID, "2025-01-03", "2025-01-06")),
      ).toEqual(["C", "D", "", "A"]);

      await deleteDaydutyRecord(GROUP_ID, id);

      expect(
        namesOf(await getDayduty(GROUP_ID, "2025-01-03", "2025-01-06")),
      ).toEqual(["C", "", "", "D"]);
    });

    it("日直のない日でない日や、もう日直を置いた日には置けないこと", async () => {
      await group
        .collection("dayduty_rules")
        .add({ enabled: true, recurrence: "RRULE:FREQ=WEEKLY;BYDAY=SA,SU" });
      await addDayduty(GROUP_ID, { date: "2025-01-04", createdBy: "teacher" });

      await expect(
        addDayduty(GROUP_ID, { date: "2025-01-04", createdBy: "teacher" }),
      ).rejects.toThrow(DaydutyNotNoDutyDayError);
      await expect(
        addDayduty(GROUP_ID, { date: "2025-01-03", createdBy: "teacher" }),
      ).rejects.toThrow(DaydutyNotNoDutyDayError);
      await expect(
        addDayduty(GROUP_ID, { date: "2024-12-28", createdBy: "teacher" }),
      ).rejects.toThrow(DaydutyNotEditableError);
    });

    it("日直をしない日に番が来た人は、決まりと一緒に出ること", async () => {
      // B は 1/2 (木) にできない
      const rule = await group
        .collection("dayduty_rules")
        .add({
          enabled: true,
          member: "B",
          recurrence: "RRULE:FREQ=WEEKLY;BYDAY=TH",
          summary: "部活",
        });

      const [day] = await getDaydutyDetails(
        GROUP_ID,
        "2025-01-02",
        "2025-01-02",
      );

      expect(day.events).toEqual([
        {
          kind: "unavailable",
          members: [{ id: "B", name: "B" }],
          result: { id: "C", name: "C" },
          rule: { id: rule.id, summary: "部活" },
        },
      ]);
    });

    it("続けて入れ替えた日は、先生が入れ替えた2人が加えた順に出て、どちらも取り消せること", async () => {
      // 1/2 の B と 1/3 の C を入れ替え、続けて 1/3 (今は B) と 1/4 の D を入れ替える
      const first = await swap("2025-01-02", "B", "2025-01-03", "C");
      const second = await swap("2025-01-03", "B", "2025-01-04", "D");

      const [day] = await getDaydutyDetails(
        GROUP_ID,
        "2025-01-03",
        "2025-01-03",
      );

      expect(day.members.map((m) => m.id)).toEqual(["D"]);
      expect(
        day.events.map((e) => [
          e.members.map((m) => m.id),
          e.result?.id,
          e.record_id,
        ]),
      ).toEqual([
        [["B", "C"], "B", first],
        [["B", "D"], "D", second],
      ]);
    });

    it("全員が日直をしない日には、誰も務めない理由の決まりが出て、番は次の日に残ること", async () => {
      // 2025-01-02 は木曜
      for (const member of ["A", "B", "C", "D"]) {
        await group
          .collection("dayduty_rules")
          .add({
            enabled: true,
            member,
            recurrence: "RRULE:FREQ=WEEKLY;BYDAY=TH",
          });
      }

      const [day, after] = await getDaydutyDetails(
        GROUP_ID,
        "2025-01-02",
        "2025-01-03",
      );

      expect(day.members).toEqual([]);
      expect(day.events.map((e) => [e.kind, e.members[0].id])).toEqual([
        ["unavailable", "B"],
        ["unavailable", "C"],
        ["unavailable", "D"],
        ["unavailable", "A"],
      ]);
      expect(day.events.every((e) => e.rule !== undefined)).toBe(true);
      expect(after.members[0].id).toBe("B");
    });

    it("過ぎた日の出来事には、取り消すための記録の ID が付かないこと", async () => {
      // 1/1 は確定し、A が務めた。1/2 の確定はまだ
      await group
        .collection("dayduty_days")
        .doc("2025-01-01")
        .set({ date: "2025-01-01", members: ["A"], turns: { A: 1 } });
      for (const [id, turns] of [
        ["A", 1],
        ["B", 0],
        ["C", 0],
        ["D", 0],
      ] as const) {
        await group.collection("dayduty_members").doc(id).set({ turns });
      }
      await skip("2025-01-02", "B");
      vi.setSystemTime(new Date("2025-01-02T23:00:00Z"));

      const [day] = await getDaydutyDetails(
        GROUP_ID,
        "2025-01-02",
        "2025-01-02",
      );

      expect(day.editable).toBe(false);
      expect(day.events).toEqual([
        {
          kind: "skip",
          members: [{ id: "B", name: "B" }],
          result: { id: "C", name: "C" },
        },
      ]);
    });

    it("ほかに務める人がいないと、スキップしても同じ人が務め、日直をしない日にすると誰も付かないこと", async () => {
      // 2025-01-02 は木曜。B のほかは選べない
      for (const member of ["A", "C", "D"]) {
        await group
          .collection("dayduty_rules")
          .add({
            enabled: true,
            member,
            recurrence: "RRULE:FREQ=WEEKLY;BYDAY=TH",
          });
      }

      const [day] = await getDaydutyDetails(
        GROUP_ID,
        "2025-01-02",
        "2025-01-02",
      );

      expect(day.members[0].id).toBe("B");
      expect(day.members[0].if_skipped).toEqual({ id: "B", name: "B" });
      expect(day.members[0]).not.toHaveProperty("if_unavailable");
    });

    it("スキップ、入れ替え、日直をしない日が重なった日は、番が来た順に並ぶこと", async () => {
      // C は 1/1 にできない。1/2 と 1/3 を入れ替え、1/1 の A をスキップ
      await group
        .collection("dayduty_rules")
        .add({
          enabled: true,
          member: "C",
          start: { date: "2025-01-01" },
          end: { date: "2025-01-02" },
        });
      const swapped = await swap("2025-01-02", "B", "2025-01-03", "C");
      const skipped = await skip("2025-01-01", "A");

      const [day] = await getDaydutyDetails(
        GROUP_ID,
        "2025-01-01",
        "2025-01-01",
      );

      // A の次の場所は C の名札なので C に回り、C はできないので B に回る
      expect(day.members.map((m) => m.id)).toEqual(["B"]);
      expect(day.events.map((e) => [e.kind, e.result?.id])).toEqual([
        ["skip", "B"],
        ["swap", "C"],
        ["unavailable", "B"],
      ]);
      expect(day.events[0].record_id).toBe(skipped);
      expect(day.events[1].record_id).toBe(swapped);
    });

    it("日直のない日には決まりと、日直を置いたときの日直が付くこと", async () => {
      // 1/4 (土) は日直のない日
      const rule = await group
        .collection("dayduty_rules")
        .add({
          enabled: true,
          recurrence: "RRULE:FREQ=WEEKLY;BYDAY=SA,SU",
          summary: "週末",
        });

      const [before] = await getDaydutyDetails(
        GROUP_ID,
        "2025-01-04",
        "2025-01-04",
      );
      expect(before).toEqual({
        date: "2025-01-04",
        editable: true,
        members: [],
        events: [
          {
            kind: "no_duty",
            members: [],
            rule: { id: rule.id, summary: "週末" },
          },
        ],
        if_added: { id: "D", name: "D" },
      });

      const id = await addDayduty(GROUP_ID, {
        date: "2025-01-04",
        createdBy: "teacher",
      });
      const [after] = await getDaydutyDetails(
        GROUP_ID,
        "2025-01-04",
        "2025-01-04",
      );
      expect(after.events).toEqual([
        {
          kind: "no_duty",
          members: [],
          rule: { id: rule.id, summary: "週末" },
        },
        {
          kind: "add",
          members: [],
          result: { id: "D", name: "D" },
          record_id: id,
        },
      ]);
      expect(after.if_added).toBeUndefined();
    });

    it("決まりが重なる日には、長く続くほうの決まりが付くこと", async () => {
      // 決まりは ID の順に読むので、選ばれない決まりを先に読ませる
      const rules = group.collection("dayduty_rules");
      await rules
        .doc("a")
        .set({
          enabled: true,
          recurrence: "RRULE:FREQ=WEEKLY;BYDAY=SA,SU",
          summary: "週末",
        });
      await rules
        .doc("b")
        .set({
          enabled: true,
          start: { date: "2025-01-02" },
          end: { date: "2025-01-05" },
          summary: "冬休み",
        });

      const days = await getDaydutyDetails(
        GROUP_ID,
        "2025-01-03",
        "2025-01-05",
      );

      expect(days.map((day) => day.events[0].rule?.summary)).toEqual([
        "冬休み",
        "冬休み",
        "週末",
      ]);
    });

    describe("置いた日直の境界", () => {
      const add = (date: string) =>
        addDayduty(GROUP_ID, { date, createdBy: "teacher" });
      // 1/4 (土)、1/5 (日) は日直のない日。置かなければ 1/3 は C、1/6 は D
      const addWeekendRule = () =>
        group
          .collection("dayduty_rules")
          .add({ enabled: true, recurrence: "RRULE:FREQ=WEEKLY;BYDAY=SA,SU" });
      const weekend = async () =>
        namesOf(await getDayduty(GROUP_ID, "2025-01-03", "2025-01-06"));

      it("今日にも置けて、過ぎたら取り消せないこと", async () => {
        await group
          .collection("dayduty_rules")
          .add({
            enabled: true,
            start: { date: "2025-01-01" },
            end: { date: "2025-01-02" },
          });
        const id = await add("2025-01-01");
        expect(
          namesOf(await getDayduty(GROUP_ID, "2025-01-01", "2025-01-02")),
        ).toEqual(["A", "B"]);

        vi.setSystemTime(new Date("2025-01-01T23:00:00Z"));

        await expect(deleteDaydutyRecord(GROUP_ID, id)).rejects.toThrow(
          DaydutyNotEditableError,
        );
      });

      it("変えられる最後の日までは置け、その次の日には置けないこと", async () => {
        // 今日の 366 日先は 2026-01-02
        await group
          .collection("dayduty_rules")
          .add({
            enabled: true,
            start: { date: "2026-01-02" },
            end: { date: "2026-01-04" },
          });

        await expect(add("2026-01-03")).rejects.toThrow(
          DaydutyNotEditableError,
        );
        await expect(add("2026-01-02")).resolves.toBeTypeOf("string");
      });

      it("置いた日の番をスキップした後に取り消すと、スキップはその番の来る日に効くこと", async () => {
        await addWeekendRule();
        const id = await add("2025-01-04");
        await skip("2025-01-04", "D");
        expect(await weekend()).toEqual(["C", "A", "", "B"]);

        await deleteDaydutyRecord(GROUP_ID, id);

        expect(await weekend()).toEqual(["C", "", "", "A"]);
      });

      it("置いた日を入れ替えた後に取り消すと、入れ替えた並びのまま後ろへずれること", async () => {
        await addWeekendRule();
        const id = await add("2025-01-04");
        await swap("2025-01-04", "D", "2025-01-06", "A");
        expect(await weekend()).toEqual(["C", "A", "", "D"]);

        await deleteDaydutyRecord(GROUP_ID, id);

        expect(
          namesOf(await getDayduty(GROUP_ID, "2025-01-03", "2025-01-07")),
        ).toEqual(["C", "", "", "A", "D"]);
      });

      it("置いた日が番の来た人の日直をしない日なら、次の人が務めること", async () => {
        await addWeekendRule();
        await group
          .collection("dayduty_rules")
          .add({
            enabled: true,
            member: "D",
            recurrence: "RRULE:FREQ=WEEKLY;BYDAY=SA",
          });

        await add("2025-01-04");

        expect(await weekend()).toEqual(["C", "A", "", "B"]);
      });

      it("後から日直のない日の決まりを消しても、日直は1人のままで、取り消せること", async () => {
        const rule = await addWeekendRule();
        const id = await add("2025-01-04");

        await rule.delete();
        expect(await weekend()).toEqual(["C", "D", "A", "B"]);
        await deleteDaydutyRecord(GROUP_ID, id);

        expect(await weekend()).toEqual(["C", "D", "A", "B"]);
      });
    });

    /** 1/1 から順に、その日の日直と、変わった人の使った番の数を帳簿に書く */
    const finalize = async (
      days: {
        date: string;
        members: string[];
        turns: Record<string, number>;
      }[],
    ) => {
      const turns: Record<string, number> = { A: 0, B: 0, C: 0, D: 0 };
      for (const day of days) {
        await group.collection("dayduty_days").doc(day.date).set(day);
        Object.assign(turns, day.turns);
      }
      for (const [id, value] of Object.entries(turns)) {
        await group.collection("dayduty_members").doc(id).set({ turns: value });
      }
    };

    it("今日の日直を次の周の人と入れ替え、今日を確定しても、残りの順番が変わらないこと", async () => {
      // 1/1 は今日の A、1/6 は次の周の B
      await swap("2025-01-01", "A", "2025-01-06", "B");
      const expected = ["B", "B", "C", "D", "A", "A"];
      expect(
        namesOf(await getDayduty(GROUP_ID, "2025-01-01", "2025-01-06")),
      ).toEqual(expected);

      await finalize([{ date: "2025-01-01", members: ["B"], turns: { B: 1 } }]);
      vi.setSystemTime(new Date("2025-01-01T23:00:00Z"));

      expect(
        namesOf(await getDayduty(GROUP_ID, "2025-01-01", "2025-01-06")),
      ).toEqual(expected);
    });

    it("変えられる最後の日までは変えられ、その次の日は変えられないこと", async () => {
      // 今日の 366 日先は 2026-01-02 の C
      await expect(skip("2026-01-03", "D")).rejects.toThrow(
        DaydutyNotEditableError,
      );
      await expect(swap("2026-01-02", "C", "2026-01-03", "D")).rejects.toThrow(
        DaydutyNotEditableError,
      );

      await swap("2026-01-01", "B", "2026-01-02", "C");
      await skip("2026-01-02", "B");

      expect(
        namesOf(await getDayduty(GROUP_ID, "2026-01-01", "2026-01-02")),
      ).toEqual(["C", "D"]);
    });

    it("後から別の変更を加えていても、入れ替えを取り消せること", async () => {
      const id = await swap("2025-01-02", "B", "2025-01-04", "D");
      await skip("2025-01-03", "C");
      expect(
        namesOf(await getDayduty(GROUP_ID, "2025-01-01", "2025-01-04")),
      ).toEqual(["A", "D", "B", "A"]);

      await deleteDaydutyRecord(GROUP_ID, id);

      expect(
        namesOf(await getDayduty(GROUP_ID, "2025-01-01", "2025-01-04")),
      ).toEqual(["A", "B", "D", "A"]);
    });

    it.each([
      { name: "確定した", finalized: true },
      { name: "確定していない", finalized: false },
    ])(
      "入れ替えた日の片方が$name過ぎた日なら、入れ替えを取り消せないこと",
      async ({ finalized }) => {
        const id = await swap("2025-01-02", "B", "2025-01-04", "D");
        await finalize([
          { date: "2025-01-01", members: ["A"], turns: { A: 1 } },
          ...(finalized
            ? [{ date: "2025-01-02", members: ["D"], turns: { D: 1 } }]
            : []),
        ]);
        // 今日は 1/3。もう片方の 1/4 はまだ来ていない
        vi.setSystemTime(new Date("2025-01-02T23:00:00Z"));

        await expect(deleteDaydutyRecord(GROUP_ID, id)).rejects.toThrow(
          DaydutyNotEditableError,
        );
      },
    );

    it("ない変更は取り消せないこと", async () => {
      await expect(deleteDaydutyRecord(GROUP_ID, "missing")).rejects.toThrow(
        DaydutyRecordNotFoundError,
      );
    });
  });
});
