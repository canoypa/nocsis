// マイグレーションの名前は _migrations のドキュメント ID とログにそのまま使うので、
// 日付の後ろは英小文字・数字・_ だけにする。
const MIGRATION_FILE = /^(\d{8}_[a-z0-9_]+)\.(?:ts|js)$/;

export const migrationName = (file: string): string | undefined =>
  MIGRATION_FILE.exec(file)?.[1];
