// グループの時間割と行事のカレンダー ID を書く。画面と API にはカレンダーを変える項目がない。
//
//   pnpm run set-calendars -- --group <id> --classes <calendarId> --events <calendarId> [--project <id>] [--yes]
//
// --project を省くとエミュレータに書く。カレンダー ID は外から来る値なので、公開ログの残る Actions からは流さない。
import { parseArgs } from "node:util";

import { selectTarget } from "./lib/target.js";

const usage = `使い方:
  pnpm run set-calendars -- --group <id> --classes <calendarId> --events <calendarId> [--project <id>] [--yes]

  --project   省略するとエミュレータに書く`;

const { values } = parseArgs({
  args: process.argv.slice(2).filter((arg, i) => !(i === 0 && arg === "--")),
  options: {
    group: { type: "string" },
    classes: { type: "string" },
    events: { type: "string" },
    project: { type: "string" },
    yes: { type: "boolean", default: false },
  },
});

const groupId = values.group?.trim();
const classes = values.classes?.trim();
const events = values.events?.trim();
if (!groupId || !classes || !events) {
  console.error(`--group / --classes / --events は必須です。\n\n${usage}`);
  process.exit(1);
}

const target = await selectTarget(values);

// 書き込み先が決まってから Firestore クライアントを初期化する
const { firestore } = await import("../src/clients/firebase.js");

// 打ち間違えた ID に書くと、そのグループを新しく作ってしまう。
const ref = firestore.collection("groups").doc(groupId);
const snapshot = await ref.get();
if (!snapshot.exists) {
  await firestore.terminate();
  console.error(`${target} にグループがありません: group:${groupId}`);
  process.exit(1);
}

await ref.update({ classes_calendar_id: classes, events_calendar_id: events });
await firestore.terminate();

console.info(`${target} の group:${groupId} にカレンダーを書きました。`);
