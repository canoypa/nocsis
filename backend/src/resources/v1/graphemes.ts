const segmenter = new Intl.Segmenter();

/**
 * 見た目の文字数 (書記素クラスタ) が limit 以下か。
 * zod の max() は UTF-16 の単位で数えるので、絵文字や合成した濁点を2つ以上に数える。
 * 画面 (Flutter の characters) も同じく書記素クラスタで数える
 */
export const withinGraphemes = (limit: number) => (text: string) =>
  [...segmenter.segment(text)].length <= limit;
