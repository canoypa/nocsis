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
  /** false (ドライラン) なら書かずに数えるだけにする */
  apply: boolean;
};

/**
 * ログと _migrations に残すのは件数だけ。ドキュメントの中身は返さない
 */
export type MigrationCounts = Record<string, number>;

/**
 * 1本のマイグレーション。途中で止まっても流し直せるように、何度流しても同じ結果になるように書く
 */
export type Migration = (ctx: MigrationContext) => Promise<MigrationCounts>;

const MIGRATIONS_COLLECTION = "_migrations";
const PAGE_SIZE = 300;

/**
 * query に当たるドキュメントをページに分けて読み、update が返した差分を書く。
 * 読むドキュメントが多くても、一度にメモリに載るのは1ページ分だけにする。
 *
 * update は新しい形になっているドキュメントには undefined を返す。二度流しても書かないので冪等になる。
 * 差分を作るのに他のドキュメントを読んでもよい。
 * 書くときは読んだ時点から変わっていないことを条件にする。動いている backend が間に書き換えたものを、
 * 古い中身から作った差分で上書きしない。その件は失敗になるので、流し直せば今の中身から作り直す。
 *
 * ページに分けるのに、query にドキュメント ID の順と件数を足す。query には等号のフィルタだけを付け、
 * 並べ替えと件数は付けない。不等号や並べ替えがあると、ID の順と合わず Firestore に断られる。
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
      writer?.update(doc.ref, data, { lastUpdateTime: doc.updateTime }).then(
        () => counts.written++,
        () => failed++,
      );
    }
    // 次のページを読む前に書き終える。書きかけを溜めない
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

/**
 * dir にあるマイグレーションを、流す順に返す
 */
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

/**
 * ログに出す失敗の内容。Firestore のエラーの文にはドキュメントのパスが入ることがあるので、コードだけにする。
 * Firestore のエラーのコードは数字。読み込みの失敗 (ERR_MODULE_NOT_FOUND など) のコードは文字列で、
 * 文がないと原因を追えないので残す
 */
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

/**
 * dir のマイグレーションのうち、_migrations に記録がないものを名前順に流す。
 * apply のときだけ書き、流し終えたものを _migrations に記録する。ドライランは何も記録しない。
 * 1本でも失敗したら、後のものは前のものに頼っているかもしれないので流さずに false を返す
 */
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
      // create にするのは、同時に2つ流れたときに、後から終えた方を失敗にして気づけるようにするため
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
