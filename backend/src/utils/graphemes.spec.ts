import { describe, expect, it } from "vitest";

import { countGraphemes } from "./graphemes.js";

describe("countGraphemes", () => {
  it.each([
    ["", 0],
    ["abc", 3],
    ["日直", 2],
    ["👨‍👩‍👧", 1],
    ["🇯🇵", 1],
    ["が", 1],
  ])("%s は %i 文字", (value, expected) => {
    expect(countGraphemes(value)).toBe(expected);
  });
});
