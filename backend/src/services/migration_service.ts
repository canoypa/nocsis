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

import { converter } from "../clients/collections.js";
import * as schema from "../schema/firestore.js";
import { migrationName } from "./migration_files.js";

export type MigrationContext = {
  firestore: Firestore;
  apply: boolean;
};

// マイグレーションが返した値は、そのままログと _migrations に残る。ドキュメントの中身が出ないように、件数だけを返す。
export type MigrationCounts = Record<string, number>;

export type Migration = (ctx: MigrationContext) => Promise<MigrationCounts>;

const PAGE_SIZE = 300;

/**
 * query はドキュメント ID の順に並べ、ページに分けて読む。そのため、query に不等号のフィルタ・並べ替え・件数を
 * 付けると、Firestore がエラーを返す。query には等号のフィルタだけを付ける。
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
      // 読んだ後に backend が書き換えたドキュメントを、古い内容から作った差分で上書きしないように、
      // 読んだ時点から変わっていないときだけ書く。
      writer?.update(doc.ref, data, { lastUpdateTime: doc.updateTime }).then(
        () => counts.written++,
        () => failed++,
      );
    }
    // メモリに載るのを1ページ分にするため、書き終えてから次のページを読む。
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

// Firestore のエラー (code が数値) のメッセージにはドキュメントのパスが入ることがあるので、ログには code だけを出す。
// モジュールの読み込みの失敗 (ERR_MODULE_NOT_FOUND など、code が文字列) は、メッセージがないと原因が分からないので残す。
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

// 後のマイグレーションは、前のものが終わった後のデータを前提にしているかもしれない。
// そのため、1本失敗したら後のものは流さない。
export const runMigrations = async (
  firestore: Firestore,
  dir: URL,
  { apply }: { apply: boolean },
): Promise<boolean> => {
  const migrations = await listMigrations(dir);
  const records = firestore
    .collection(schema.migrations.path)
    .withConverter(converter(schema.migrations));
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
      // 同時に2つ流れたときに、後から終わった方がエラーになって気づけるように、記録は set ではなく create で書く。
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
