// 日付の後ろに英小文字・数字・_ のほかを許さない。名前を _migrations のドキュメント ID とログにそのまま使うから。
const MIGRATION_FILE = /^(\d{8}_[a-z0-9_]+)\.(?:ts|js)$/;

export const migrationName = (file: string): string | undefined =>
  MIGRATION_FILE.exec(file)?.[1];
