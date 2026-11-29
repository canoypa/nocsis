/**
 * マイグレーションのファイル名は「作った日付_何をするか」。名前順が流す順になる。
 * 文字を絞るのは、名前を _migrations の doc ID とログにそのまま使うため。
 * テスト (.spec.ts) と補助のファイルは、この形に当たらないので流さない。
 */
const MIGRATION_FILE = /^(\d{8}_[a-z0-9_]+)\.(?:ts|js)$/;

/**
 * マイグレーションのファイルならその名前 (拡張子を除く) を、そうでなければ undefined を返す
 */
export const migrationName = (file: string): string | undefined =>
  MIGRATION_FILE.exec(file)?.[1];
