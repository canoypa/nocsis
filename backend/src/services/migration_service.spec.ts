import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { firestore } from "../clients/firebase.js";
import { migrationName } from "./migration_files.js";
import {
  listMigrations,
  runMigrations,
  updateDocuments,
} from "./migration_service.js";

const fixtures = (name: string) =>
  new URL(`../../tests/fixtures/migrations/${name}/`, import.meta.url);
const realMigrations = new URL("../migrations/", import.meta.url);

const items = firestore.collection("migration_test_items");
const records = firestore.collection("_migrations");

const deleteAll = async (query: FirebaseFirestore.Query) => {
  for (const doc of (await query.get()).docs) await doc.ref.delete();
};

const itemsById = async () =>
  Object.fromEntries((await items.get()).docs.map((d) => [d.id, d.data()]));

const recordedNames = async () =>
  (await records.get()).docs.map((doc) => doc.id).toSorted();

const renameTitle = (apply: boolean) =>
  updateDocuments({ firestore, apply }, items, (doc) =>
    doc.get("title") === undefined
      ? undefined
      : { name: doc.get("title") as string },
  );

beforeEach(async () => {
  vi.spyOn(console, "info").mockImplementation(() => {});
  vi.spyOn(console, "error").mockImplementation(() => {});
  await items.doc("old").set({ title: "古い形" });
  await items.doc("new").set({ name: "新しい形" });
});

afterEach(async () => {
  await deleteAll(items);
  await deleteAll(records);
});

describe("migrationName", () => {
  it.each([
    ["20261129_noop.ts", "20261129_noop"],
    ["20261129_noop.js", "20261129_noop"],
  ])("%s は %s として流す", (file, name) => {
    expect(migrationName(file)).toBe(name);
  });

  it.each(["20261129_noop.spec.ts", "20261129_noop.js.map", "helper.ts"])(
    "%s は流さない",
    (file) => {
      expect(migrationName(file)).toBeUndefined();
    },
  );

  it.each([
    "29112026_ddmmyyyy.ts",
    "261129_yymmdd.ts",
    "20261329_no_month.ts",
    "20260230_no_day.ts",
    "20261129_Upper.ts",
    "20261129_a-b.ts",
    "20261129_.ts",
  ])("%s はエラーにする", (file) => {
    expect(() => migrationName(file)).toThrow("YYYYMMDD_name.ts");
  });
});

describe("updateDocuments", () => {
  it("古い形のものだけを新しい形にする", async () => {
    const counts = await renameTitle(true);

    expect(counts).toEqual({ scanned: 2, matched: 1, written: 1 });
    expect(await itemsById()).toEqual({
      old: { title: "古い形", name: "古い形" },
      new: { name: "新しい形" },
    });
  });

  it("ページを跨いでも全部を読む", async () => {
    const batch = firestore.batch();
    for (let i = 0; i < 650; i++) {
      batch.set(items.doc(`many_${String(i).padStart(3, "0")}`), {
        title: `${i}`,
      });
    }
    await batch.commit();

    const counts = await renameTitle(true);

    expect(counts).toEqual({ scanned: 652, matched: 651, written: 651 });
    expect((await items.where("name", "==", "649").get()).size).toBe(1);
  });

  it("ドライランは数えるだけで書かない", async () => {
    const before = await itemsById();

    const counts = await renameTitle(false);

    expect(counts).toEqual({ scanned: 2, matched: 1, written: 0 });
    expect(await itemsById()).toEqual(before);
  });

  it("読んだ後に書き換えられたものは上書きせずに失敗にする", async () => {
    await expect(
      updateDocuments({ firestore, apply: true }, items, async (doc) => {
        if (doc.id !== "old") return undefined;
        await items.doc("old").set({ title: "書き換えた" });
        return { name: doc.get("title") as string };
      }),
    ).rejects.toThrow("1 件の書き込みに失敗しました");
    expect(await itemsById()).toMatchObject({ old: { title: "書き換えた" } });
    expect((await items.doc("old").get()).get("name")).toBeUndefined();
  });
});

describe("runMigrations", () => {
  it("未実行のものを流し、記録する", async () => {
    expect(
      await runMigrations(firestore, fixtures("ok"), { apply: true }),
    ).toBe(true);

    expect(await itemsById()).toEqual({
      old: { name: "古い形" },
      new: { name: "新しい形" },
    });
    expect(await recordedNames()).toEqual([
      "20260101_rename_title",
      "20260102_count",
    ]);
  });

  it("名前順に、前のものが書き終えてから次を流す", async () => {
    await runMigrations(firestore, fixtures("ok"), { apply: true });

    expect((await records.doc("20260102_count").get()).get("counts")).toEqual({
      with_title: 0,
    });
  });

  it("二度流しても結果は変わらない", async () => {
    await runMigrations(firestore, fixtures("ok"), { apply: true });
    const first = await itemsById();
    const updatedAt = (await items.doc("old").get()).updateTime;

    expect(
      await runMigrations(firestore, fixtures("ok"), { apply: true }),
    ).toBe(true);

    expect(await itemsById()).toEqual(first);
    expect((await items.doc("old").get()).updateTime).toEqual(updatedAt);
  });

  it("記録を消して流し直しても、新しい形のものは書かない", async () => {
    await runMigrations(firestore, fixtures("ok"), { apply: true });
    const first = await itemsById();
    await deleteAll(records);

    expect(
      await runMigrations(firestore, fixtures("ok"), { apply: true }),
    ).toBe(true);

    expect(await itemsById()).toEqual(first);
  });

  it("実行済みのものは飛ばす", async () => {
    await records.doc("20260101_rename_title").set({ counts: {} });

    expect(
      await runMigrations(firestore, fixtures("ok"), { apply: true }),
    ).toBe(true);

    expect(await itemsById()).toEqual({
      old: { title: "古い形" },
      new: { name: "新しい形" },
    });
    expect((await records.doc("20260102_count").get()).get("counts")).toEqual({
      with_title: 1,
    });
  });

  it("ドライランは書かず、記録もしない", async () => {
    const before = await itemsById();

    expect(
      await runMigrations(firestore, fixtures("ok"), { apply: false }),
    ).toBe(true);

    expect(await itemsById()).toEqual(before);
    expect(await recordedNames()).toEqual([]);
  });

  it("失敗したら、後のものを流さずに false を返す", async () => {
    expect(
      await runMigrations(firestore, fixtures("failing"), { apply: true }),
    ).toBe(false);

    expect(await recordedNames()).toEqual([]);
  });

  it("migrate を export していないファイルは失敗にする", async () => {
    expect(
      await runMigrations(firestore, fixtures("no_export"), { apply: true }),
    ).toBe(false);
  });

  it("ログに中身を出さない", async () => {
    await runMigrations(firestore, fixtures("ok"), { apply: true });

    const logged = JSON.stringify(vi.mocked(console.info).mock.calls);
    expect(logged).not.toContain("古い形");
  });
});

describe("リポジトリのマイグレーション", () => {
  it("すべて読めて、ドライランで流せる", async () => {
    const migrations = await listMigrations(realMigrations);

    expect(migrations.length).toBeGreaterThan(0);
    expect(
      await runMigrations(firestore, realMigrations, { apply: false }),
    ).toBe(true);
    expect(console.error).not.toHaveBeenCalled();
  });
});
