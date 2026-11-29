import { readdir } from "node:fs/promises";

import {
  FieldPath,
  FieldValue,
  type DocumentData,
  type Firestore,
  type Query,
  type QueryDocumentSnapshot,
  type UpdateData,
} from "firebase-admin/firestore";

import { migrationName } from "./migration_files.js";

export type MigrationContext = {
  firestore: Firestore;
  apply: boolean;
};

// 件数のほかを返さない。返したものはそのままログと _migrations に残るので、ドキュメントの中身が出てしまうから。
export type MigrationCounts = Record<string, number>;

export type Migration = (ctx: MigrationContext) => Promise<MigrationCounts>;

const MIGRATIONS_COLLECTION = "_migrations";
const PAGE_SIZE = 300;

/**
 * query に不等号のフィルタ・並べ替え・件数を付けない。ページに分けるのにドキュメント ID の順と件数を足すので、
 * それと合わずに Firestore に断られるから。
 */
export const updateDocuments = async (
  { firestore, apply }: MigrationContext,
  query: Query,
  update: (
    doc: QueryDocumentSnapshot,
  ) =>
    | UpdateData<DocumentData>
    | undefined
    | Promise<UpdateData<DocumentData> | undefined>,
): Promise<{ scanned: number; matched: number; written: number }> => {
  const counts = { scanned: 0, matched: 0, written: 0 };
  let failed = 0;
  const writer = apply ? firestore.bulkWriter() : undefined;

  let last: QueryDocumentSnapshot | undefined;
  for (;;) {
    let page = query.orderBy(FieldPath.documentId()).limit(PAGE_SIZE);
    if (last !== undefined) page = page.startAfter(last);
    const { docs } = await page.get();

    for (const doc of docs) {
      counts.scanned++;
      const data = await update(doc);
      if (data === undefined) continue;
      counts.matched++;
      // 読んだ後に変わったドキュメントを上書きしない。動いている backend が間に書いたものを、
      // 古い中身から作った差分で消してしまうから。
      writer?.update(doc.ref, data, { lastUpdateTime: doc.updateTime }).then(
        () => counts.written++,
        () => failed++,
      );
    }
    // 書き込みを溜めたまま次のページを読まない。メモリに載るのを1ページ分にするため。
    await writer?.flush();

    if (docs.length < PAGE_SIZE) break;
    last = docs.at(-1);
  }
  await writer?.close();

  if (failed > 0) {
    throw new Error(`${failed} 件の書き込みに失敗しました`, { cause: counts });
  }
  return counts;
};

type MigrationFile = { name: string; file: string };

export const listMigrations = async (dir: URL): Promise<MigrationFile[]> =>
  (await readdir(dir))
    .flatMap((file) => {
      const name = migrationName(file);
      return name === undefined ? [] : [{ name, file }];
    })
    .toSorted((a, b) => (a.name < b.name ? -1 : 1));

const loadMigration = async (dir: URL, file: string): Promise<Migration> => {
  const mod = (await import(new URL(file, dir).href)) as {
    migrate?: unknown;
  };
  if (typeof mod.migrate !== "function") {
    throw new Error(`${file} が migrate を export していません`);
  }
  return mod.migrate as Migration;
};

// Firestore のエラー (コードが数字) の文をログに出さない。ドキュメントのパスが入ることがあるから。
// 読み込みの失敗 (ERR_MODULE_NOT_FOUND など、コードが文字列) の文は消さない。文がないと原因を追えないから。
const describeError = (err: unknown) => {
  if (
    typeof err === "object" &&
    err !== null &&
    "code" in err &&
    typeof err.code === "number"
  ) {
    return { code: err.code };
  }
  return err instanceof Error
    ? { error: err.message, ...(err.cause ? { counts: err.cause } : {}) }
    : { error: String(err) };
};

// 失敗した後のものを流さない。前のものが書き終えた形を前提にしているかもしれないから。
export const runMigrations = async (
  firestore: Firestore,
  dir: URL,
  { apply }: { apply: boolean },
): Promise<boolean> => {
  const migrations = await listMigrations(dir);
  const records = firestore.collection(MIGRATIONS_COLLECTION);
  const done = new Set(
    (await records.select().get()).docs.map((doc) => doc.id),
  );
  const pending = migrations.filter(({ name }) => !done.has(name));
  console.info("マイグレーションを流します", {
    apply,
    total: migrations.length,
    pending: pending.length,
  });

  for (const { name, file } of pending) {
    try {
      const migrate = await loadMigration(dir, file);
      const counts = await migrate({ firestore, apply });
      console.info("マイグレーションを流しました", { name, apply, ...counts });
      // 記録を set で書かない。同時に2つ流れたときに、後から終えた方を失敗にして気づくため。
      if (apply) {
        await records
          .doc(name)
          .create({ applied_at: FieldValue.serverTimestamp(), counts });
      }
    } catch (err) {
      console.error("マイグレーションに失敗しました", {
        name,
        apply,
        ...describeError(err),
      });
      return false;
    }
  }
  return true;
};
