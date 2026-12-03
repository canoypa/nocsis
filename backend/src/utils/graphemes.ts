const segmenter = new Intl.Segmenter();

// String の length や zod の max() は UTF-16 で数えるので、絵文字や濁点を合成した文字が2文字以上になる
export const countGraphemes = (value: string) =>
  [...segmenter.segment(value)].length;
