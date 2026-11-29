// マイグレーションは名前順に流すので、名前は YYYYMMDD の日付から始める。日付の後ろは、
// _migrations のドキュメント ID とログにそのまま使うので、英小文字・数字・_ だけにする。
const MIGRATION_FILE = /^((\d{4})(\d{2})(\d{2})_[a-z0-9_]+)\.(?:ts|js)$/;

const isDate = (year: string, month: string, day: string) => {
  const date = new Date(Date.UTC(Number(year), Number(month) - 1, Number(day)));
  return (
    date.getUTCFullYear() === Number(year) &&
    date.getUTCMonth() === Number(month) - 1 &&
    date.getUTCDate() === Number(day)
  );
};

/**
 * 数字で始まるファイルはマイグレーションとして扱う。形が違うまま黙って飛ばすと、流れないことにも
 * 順番が狂ったことにも気づけないので、YYYYMMDD_name.ts の形でなければエラーにする。
 */
export const migrationName = (file: string): string | undefined => {
  if (!/^\d/.test(file) || /\.(?:spec\.ts|map)$/.test(file)) return undefined;
  const match = MIGRATION_FILE.exec(file);
  if (match === null || !isDate(match[2], match[3], match[4])) {
    throw new Error(
      `${file} はマイグレーションのファイル名の形 (YYYYMMDD_name.ts) になっていません`,
    );
  }
  return match[1];
};
