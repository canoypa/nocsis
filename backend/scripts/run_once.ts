// scripts/once にある、一度だけ流す処理を、名前を指定して1つ流す。
//
//   pnpm run once -- <名前> [--project <id>] [--apply] [--yes]
//
// --apply を付けなければ、対象と件数を出すだけで書かない。--project を省くとエミュレータを対象にする。
// 対象のグループなどをそのまま出すので、公開ログの残る Actions からは流さない。
import { existsSync } from "node:fs";
import { parseArgs } from "node:util";

import type { OneOff } from "./lib/one_off.js";
import { selectTarget } from "./lib/target.js";

const { values, positionals } = parseArgs({
  args: process.argv.slice(2).filter((arg, i) => !(i === 0 && arg === "--")),
  allowPositionals: true,
  options: {
    project: { type: "string" },
    apply: { type: "boolean", default: false },
    yes: { type: "boolean", default: false },
  },
});
const { apply } = values;

const [name, ...rest] = positionals;
if (name === undefined || rest.length > 0 || !/^\w+$/.test(name)) {
  console.error(
    "使い方:\n  pnpm run once -- <名前> [--project <id>] [--apply] [--yes]",
  );
  process.exit(1);
}
const file = new URL(`./once/${name}.ts`, import.meta.url);
if (!existsSync(file)) {
  console.error(`scripts/once/${name}.ts がありません`);
  process.exit(1);
}

const target = await selectTarget(values);

// 書き込み先が決まってから Firestore クライアントを初期化する
const { firestore } = await import("../src/clients/firebase.js");
const { run } = (await import(file.href)) as { run: OneOff };

console.info(
  `${target} で ${name} を流します (${apply ? "書き込む" : "対象を調べるだけ"})。`,
);
const counts = await run({ firestore, apply });
console.info(
  apply
    ? "書き込みました。"
    : "まだ書いていません。書くときは --apply を付けます。",
  counts,
);

await firestore.terminate();
