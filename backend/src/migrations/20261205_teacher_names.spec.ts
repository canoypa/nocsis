import { afterEach, describe, expect, it } from "vitest";

import { firestore } from "../clients/firebase.js";
import { migrate } from "./20261205_teacher_names.js";

const clear = async () => {
  const snapshot = await firestore.collection("classmates").get();
  await Promise.all(snapshot.docs.map((doc) => doc.ref.delete()));
};

afterEach(clear);

const names = async () =>
  Object.fromEntries(
    (await firestore.collection("classmates").get()).docs.map((doc) => [
      doc.id,
      doc.get("name") as string | undefined,
    ]),
  );

describe("先生の名前", () => {
  it("名前の無い先生に、グループごとに数えた「先生 n」を入れる", async () => {
    const seed = (id: string, data: Record<string, unknown>) =>
      firestore.doc(`classmates/${id}`).set(data);
    await seed("a", { group_id: "g1", role: "teacher" });
    await seed("b", { group_id: "g1", role: "teacher", name: "山田" });
    await seed("c", { group_id: "g1", role: "teacher" });
    await seed("d", { group_id: "g2", role: "teacher" });
    await seed("e", {
      group_id: "g1",
      role: "student",
      stuNo: 1,
      name: "生徒",
    });

    const counts = await migrate({ firestore, apply: true });

    expect(counts).toMatchObject({ scanned: 4, matched: 3, written: 3 });
    expect(await names()).toEqual({
      a: "先生 1",
      b: "山田",
      c: "先生 3",
      d: "先生 1",
      e: "生徒",
    });
  });

  it("流し直しても変えない", async () => {
    await firestore
      .doc("classmates/a")
      .set({ group_id: "g1", role: "teacher" });
    await migrate({ firestore, apply: true });

    const counts = await migrate({ firestore, apply: true });

    expect(counts).toMatchObject({ matched: 0 });
    expect(await names()).toEqual({ a: "先生 1" });
  });
});
