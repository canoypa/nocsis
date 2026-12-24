import { describe, expect, it } from "vitest";

import {
  computeDayduty,
  type DaydutyOp,
  type DaydutyRule,
} from "./dayduty_calc.js";

const order = ["A", "B", "C", "D"];
const start = { A: 0, B: 0, C: 0, D: 0 };

const membersOf = (result: ReturnType<typeof computeDayduty>) =>
  result.days.map((day) => day.members.join(""));

describe("computeDayduty", () => {
  it("決めた順番に1人ずつ回ること", () => {
    const result = computeDayduty({
      order,
      turns: start,
      from: "2026-11-30",
      to: "2026-12-05",
      ops: [],
      rules: [],
    });

    expect(membersOf(result)).toEqual(["A", "B", "C", "D", "A", "B"]);
  });

  it("使った番の数が少ない人から選ぶこと", () => {
    const result = computeDayduty({
      order,
      turns: { A: 1, B: 1, C: 0, D: 0 },
      from: "2026-11-30",
      to: "2026-12-02",
      ops: [],
      rules: [],
    });

    expect(membersOf(result)).toEqual(["C", "D", "A"]);
  });

  it("飛ばした人の番が、その周だけなくなること", () => {
    // 12/1 の B を飛ばす
    const result = computeDayduty({
      order,
      turns: start,
      from: "2026-11-30",
      to: "2026-12-04",
      ops: [{ date: "2026-12-01", kind: "skip", member: "B", turn: 0 }],
      rules: [],
    });

    expect(membersOf(result)).toEqual(["A", "C", "D", "A", "B"]);
  });

  it("スキップは入れた日でなく、その番が来た日に効くこと", () => {
    // 12/2 に入れた A の 0 回目の番のスキップ。前の日が変わって A の番は 11/30 に来た
    const result = computeDayduty({
      order,
      turns: start,
      from: "2026-11-30",
      to: "2026-12-04",
      ops: [{ date: "2026-12-02", kind: "skip", member: "A", turn: 0 }],
      rules: [],
    });

    expect(membersOf(result)).toEqual(["B", "C", "D", "A", "B"]);
    expect(result.days[0].skipped).toEqual([
      { place: { member: "A", turn: 0 }, tag: { member: "A", turn: 0 } },
    ]);
  });

  it("前の日をスキップして番が早まっても、スキップはその番に効くこと", () => {
    // 12/2 の C をスキップした後に 11/30 の A をスキップした。C の番は 12/1 に来る
    const result = computeDayduty({
      order,
      turns: start,
      from: "2026-11-30",
      to: "2026-12-03",
      ops: [
        { date: "2026-12-02", kind: "skip", member: "C", turn: 0 },
        { date: "2026-11-30", kind: "skip", member: "A", turn: 0 },
      ],
      rules: [],
    });

    expect(membersOf(result)).toEqual(["B", "D", "A", "B"]);
  });

  it("番が入れた日より遅れても、スキップはその番に効くこと", () => {
    // 前の日をスキップしていたとき、12/1 に来ていた C をスキップした。前の日のスキップを取り消し、C の番は 12/2 に来る
    const result = computeDayduty({
      order,
      turns: start,
      from: "2026-11-30",
      to: "2026-12-03",
      ops: [{ date: "2026-12-01", kind: "skip", member: "C", turn: 0 }],
      rules: [],
    });

    expect(membersOf(result)).toEqual(["A", "B", "D", "A"]);
  });

  it("名簿にいない人を飛ばしても、何も変わらないこと", () => {
    const result = computeDayduty({
      order,
      turns: start,
      from: "2026-11-30",
      to: "2026-12-01",
      ops: [{ date: "2026-11-30", kind: "skip", member: "Z", turn: 0 }],
      rules: [],
    });

    expect(membersOf(result)).toEqual(["A", "B"]);
  });

  it("選ばれない曜日に回ってきた番は、なくなること", () => {
    // 2026-11-25 は水曜
    const rules: DaydutyRule[] = [
      { member: "B", recurrence: "RRULE:FREQ=WEEKLY;BYDAY=WE" },
    ];
    const result = computeDayduty({
      order,
      turns: start,
      from: "2026-11-24",
      to: "2026-11-28",
      ops: [],
      rules,
    });

    expect(membersOf(result)).toEqual(["A", "C", "D", "A", "B"]);
  });

  it("選ばれない期間の間は回らず、明けたら順番どおりに戻ること", () => {
    const rules: DaydutyRule[] = [
      {
        member: "B",
        start: { date: "2026-12-02" },
        end: { date: "2026-12-08" },
      },
    ];
    const result = computeDayduty({
      order,
      turns: start,
      from: "2026-12-01",
      to: "2026-12-11",
      ops: [],
      rules,
    });

    expect(membersOf(result)).toEqual([
      "A",
      "C",
      "D",
      "A",
      "C",
      "D",
      "A",
      "B",
      "C",
      "D",
      "A",
    ]);
  });

  it("選ばれない日でも、番が回ってこなければ何も変わらないこと", () => {
    const rules: DaydutyRule[] = [
      {
        member: "D",
        start: { date: "2026-11-30" },
        end: { date: "2026-12-01" },
      },
    ];
    const result = computeDayduty({
      order,
      turns: start,
      from: "2026-11-30",
      to: "2026-12-03",
      ops: [],
      rules,
    });

    expect(membersOf(result)).toEqual(["A", "B", "C", "D"]);
  });

  it("全員が選ばれない日は、日直がいないこと", () => {
    const rules: DaydutyRule[] = order.map((member) => ({
      member,
      recurrence: "RRULE:FREQ=WEEKLY;BYDAY=MO",
    }));
    // 2026-11-30 は月曜
    const result = computeDayduty({
      order,
      turns: start,
      from: "2026-11-29",
      to: "2026-12-01",
      ops: [],
      rules,
    });

    expect(membersOf(result)).toEqual(["A", "", "B"]);
  });

  it("日直のない日は誰も選ばず、誰の番も使わないこと", () => {
    // 2026-12-05 と 12/6 は土日
    const result = computeDayduty({
      order,
      turns: start,
      from: "2026-12-03",
      to: "2026-12-08",
      ops: [],
      rules: [{ recurrence: "RRULE:FREQ=WEEKLY;BYDAY=SA,SU" }],
    });

    expect(membersOf(result)).toEqual(["A", "B", "", "", "C", "D"]);
    expect(result.days[2].turns).toEqual({});
    expect(result.days[3].turns).toEqual({});
  });

  it("日直のない日に日直を置くと、その日は続きの人が務めること", () => {
    // 2026-12-05 と 12/6 は土日。12/5 にだけ日直を置いた
    const result = computeDayduty({
      order,
      turns: start,
      from: "2026-12-04",
      to: "2026-12-07",
      ops: [{ date: "2026-12-05", kind: "add" }],
      rules: [{ recurrence: "RRULE:FREQ=WEEKLY;BYDAY=SA,SU" }],
    });

    expect(membersOf(result)).toEqual(["A", "B", "", "C"]);
  });

  it("日直のない日に除外日が重なっても、除外日の人の番を使わないこと", () => {
    const result = computeDayduty({
      order,
      turns: start,
      from: "2026-12-05",
      to: "2026-12-07",
      ops: [],
      rules: [
        { recurrence: "RRULE:FREQ=WEEKLY;BYDAY=SA,SU" },
        { member: "A", recurrence: "RRULE:FREQ=WEEKLY;BYDAY=SA" },
      ],
    });

    expect(membersOf(result)).toEqual(["", "", "A"]);
  });

  it("スキップした日を後から日直のない日にしても、スキップは次にその番が来た日に効くこと", () => {
    // 12/5 の A をスキップした後、12/5 を日直のない日にした
    const result = computeDayduty({
      order,
      turns: start,
      from: "2026-12-05",
      to: "2026-12-06",
      ops: [{ date: "2026-12-05", kind: "skip", member: "A", turn: 0 }],
      rules: [{ start: { date: "2026-12-05" }, end: { date: "2026-12-06" } }],
    });

    expect(membersOf(result)).toEqual(["", "B"]);
    expect(result.days[0].turns).toEqual({});
  });

  it("名簿に入った人は、次の周の自分の位置から入ること", () => {
    // A と B が済んだ周の途中で E が入る
    const result = computeDayduty({
      order: [...order, "E"],
      turns: { A: 1, B: 1, C: 0, D: 0 },
      from: "2026-12-01",
      to: "2026-12-08",
      ops: [],
      rules: [],
    });

    expect(membersOf(result)).toEqual(["C", "D", "A", "B", "C", "D", "E", "A"]);
  });

  it("名簿から抜けた人は選ばないこと", () => {
    const result = computeDayduty({
      order: ["A", "C", "D"],
      turns: { A: 1, B: 0, C: 0, D: 0 },
      from: "2026-12-01",
      to: "2026-12-03",
      ops: [],
      rules: [],
    });

    expect(membersOf(result)).toEqual(["C", "D", "A"]);
  });

  it("その日に使った番の数が変わった人と、変わった後の値を返すこと", () => {
    const result = computeDayduty({
      order: [...order, "E"],
      turns: { A: 5, B: 4, C: 4, D: 4 },
      from: "2026-12-01",
      to: "2026-12-02",
      ops: [{ date: "2026-12-02", kind: "skip", member: "C", turn: 4 }],
      rules: [],
    });

    expect(result.days).toEqual([
      {
        date: "2026-12-01",
        members: ["B"],
        served: [
          { place: { member: "B", turn: 4 }, tag: { member: "B", turn: 4 } },
        ],
        skipped: [],
        steps: [
          {
            kind: "served",
            place: { member: "B", turn: 4 },
            tag: { member: "B", turn: 4 },
          },
        ],
        turns: { B: 5, E: 5 },
      },
      {
        date: "2026-12-02",
        members: ["D"],
        served: [
          { place: { member: "D", turn: 4 }, tag: { member: "D", turn: 4 } },
        ],
        skipped: [
          { place: { member: "C", turn: 4 }, tag: { member: "C", turn: 4 } },
        ],
        steps: [
          {
            kind: "skipped",
            place: { member: "C", turn: 4 },
            tag: { member: "C", turn: 4 },
          },
          {
            kind: "served",
            place: { member: "D", turn: 4 },
            tag: { member: "D", turn: 4 },
          },
        ],
        turns: { C: 5, D: 5 },
      },
    ]);
    expect(result.turns).toEqual({ A: 5, B: 5, C: 5, D: 5, E: 5 });
  });

  describe("入れ替え", () => {
    const order5 = ["A", "B", "C", "D", "E"];
    // 12/1 から A B C D E。12/2 の B と 12/3 の C を入れ替える
    const swap = {
      date: "2026-12-02",
      kind: "swap" as const,
      a: { member: "B", turn: 0 },
      b: { member: "C", turn: 0 },
    };
    const compute = (ops: DaydutyOp[], rules: DaydutyRule[] = []) =>
      membersOf(
        computeDayduty({
          order: order5,
          turns: {},
          from: "2026-12-01",
          to: "2026-12-05",
          ops,
          rules,
        }),
      );

    it("2人の順番が入れ替わること", () => {
      expect(compute([swap])).toEqual(["A", "C", "B", "D", "E"]);
    });

    it("前の日の番がなくなると、入れ替えた並びのまま全員と一緒に繰り上がること", () => {
      const skipA = {
        date: "2026-12-01",
        kind: "skip" as const,
        member: "A",
        turn: 0,
      };
      expect(compute([swap, skipA])).toEqual(["C", "B", "D", "E", "A"]);
    });

    it("繰り上がった先がその人のできない日なら、その番はなくなること", () => {
      const skipA = {
        date: "2026-12-01",
        kind: "skip" as const,
        member: "A",
        turn: 0,
      };
      // B は 12/2 にできない
      const rules = [
        {
          member: "B",
          start: { date: "2026-12-02" },
          end: { date: "2026-12-03" },
        },
      ];
      expect(compute([swap, skipA], rules)).toEqual(["C", "D", "E", "A", "B"]);
    });

    it("入れ替えた番を、さらに別の人と入れ替えられること", () => {
      // A C B D E の 12/3 の B (場所は C の番) を、12/4 の D と入れ替える
      const again = {
        date: "2026-12-03",
        kind: "swap" as const,
        a: { member: "C", turn: 0 },
        b: { member: "D", turn: 0 },
      };
      expect(compute([swap, again])).toEqual(["A", "C", "D", "B", "E"]);
    });

    it("入れ替えた番をスキップすると、名札と一緒に動いた番がなくなること", () => {
      // 12/3 の B (B の 0 回目の名札) をスキップする
      const skipB = {
        date: "2026-12-03",
        kind: "skip" as const,
        member: "B",
        turn: 0,
      };
      const result = computeDayduty({
        order: order5,
        turns: {},
        from: "2026-12-01",
        to: "2026-12-05",
        ops: [swap, skipB],
        rules: [],
      });
      expect(membersOf(result)).toEqual(["A", "C", "D", "E", "A"]);
      expect(result.days[2].skipped).toEqual([
        { place: { member: "C", turn: 0 }, tag: { member: "B", turn: 0 } },
      ]);
    });

    it("別の周の番と入れ替えても、2つの日だけが入れ替わること", () => {
      // 12/1 の A と、次の周の 12/7 の B
      const result = computeDayduty({
        order: order5,
        turns: {},
        from: "2026-12-01",
        to: "2026-12-10",
        ops: [
          {
            date: "2026-12-01",
            kind: "swap",
            a: { member: "A", turn: 0 },
            b: { member: "B", turn: 1 },
          },
        ],
        rules: [],
      });
      expect(membersOf(result).join("")).toBe("BBCDEAACDE");
    });

    it("同じ人の別の周の番どうしを入れ替えても、日直は変わらないこと", () => {
      const result = computeDayduty({
        order: order5,
        turns: {},
        from: "2026-12-01",
        to: "2026-12-10",
        ops: [
          {
            date: "2026-12-01",
            kind: "swap",
            a: { member: "A", turn: 0 },
            b: { member: "A", turn: 1 },
          },
        ],
        rules: [],
      });
      expect(membersOf(result).join("")).toBe("ABCDEABCDE");
    });

    it.each([
      { order: ["A", "B"], b: { member: "B", turn: 0 }, expected: "BAAB" },
      { order: ["A"], b: { member: "A", turn: 1 }, expected: "AAAA" },
    ])(
      "生徒が $order.length 人でも入れ替えられること",
      ({ order, b, expected }) => {
        const result = computeDayduty({
          order,
          turns: {},
          from: "2026-12-01",
          to: "2026-12-04",
          ops: [
            {
              date: "2026-12-01",
              kind: "swap",
              a: { member: "A", turn: 0 },
              b,
            },
          ],
          rules: [],
        });
        expect(membersOf(result).join("")).toBe(expected);
      },
    );

    it("入れ替えた人が名簿から抜けても、残った人の番は変わらないこと", () => {
      // 12/2 の B と 12/3 の C を入れ替えた後、C が抜けた。C の名札の場所は誰も務めず、
      // B が持つ C の場所は、その周のいる人の後ろに来る
      const result = computeDayduty({
        order: ["A", "B", "D", "E"],
        turns: {},
        from: "2026-12-01",
        to: "2026-12-05",
        ops: [swap],
        rules: [],
      });
      expect(membersOf(result)).toEqual(["A", "D", "E", "B", "A"]);
    });
  });

  it("名簿が空なら、どの日も日直がいないこと", () => {
    const result = computeDayduty({
      order: [],
      turns: {},
      from: "2026-12-01",
      to: "2026-12-02",
      ops: [],
      rules: [],
    });

    expect(membersOf(result)).toEqual(["", ""]);
  });
});
