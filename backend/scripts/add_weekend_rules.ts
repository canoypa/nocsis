// 土日の日直のない日を、無効な状態で各グループに入れる。何度流しても二重には入らない。
//
//   pnpm run add-weekend-rules -- [--project <id>] [--apply] [--yes]
//
// --apply を付けなければ、対象のグループを出すだけで書かない。--project を省くとエミュレータを対象にする。
// グループの名前と ID をそのまま出すので、公開ログの残る Actions からは流さない。
import { parseArgs } from "node:util";

import { selectTarget } from "./lib/target.js";
import { addWeekendRules } from "./lib/weekend_rules.js";

const { values } = parseArgs({
  args: process.argv.slice(2).filter((arg, i) => !(i === 0 && arg === "--")),
  options: {
    project: { type: "string" },
    apply: { type: "boolean", default: false },
    yes: { type: "boolean", default: false },
  },
});

const target = await selectTarget(values);

// 書き込み先が決まってから Firestore クライアントを初期化する
const { firestore } = await import("../src/clients/firebase.js");

const groups = await addWeekendRules(firestore, { apply: values.apply });
for (const { id, name, missing } of groups) {
  const result = missing
    ? values.apply
      ? "入れました"
      : "入れます"
    : "土日の決まりがあるので入れません";
  console.info(`${name} (${id}): ${result}`);
}

const count = groups.filter(({ missing }) => missing).length;
console.info(
  values.apply
    ? `${target} の ${groups.length} グループのうち、${count} グループに入れました。`
    : `${target} の ${groups.length} グループのうち、${count} グループが対象です。まだ書いていません。書くときは --apply を付けます。`,
);

await firestore.terminate();
