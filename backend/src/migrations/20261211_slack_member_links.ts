import {
  FieldPath,
  FieldValue,
  type DocumentSnapshot,
  type QueryDocumentSnapshot,
} from "firebase-admin/firestore";

import type { Migration } from "../services/migration_service.js";

const PAGE_SIZE = 300;

type Outcome = "moved" | "superseded" | "dropped" | "invalid";

/**
 * 古い値をどうするか。member_links に結びつけがある人は、読む側がそちらを優先しているので、それを残す。
 * 空文字は結びついていない印で、抜けた生徒には結びつけを作らない (抜けるときに消している) ので、どちらも移さずに消す
 */
const decide = (member: DocumentSnapshot, linked: boolean): Outcome => {
  const legacy = member.get("slackUserId") as unknown;
  if (typeof legacy !== "string" || typeof member.get("group_id") !== "string")
    return "invalid";
  if (legacy === "" || member.get("left_date") !== undefined) return "dropped";
  return linked ? "superseded" : "moved";
};

/**
 * classmates に残る Slack の ID (slackUserId) を member_links に移し、classmates から消す。
 * 形の読めない行は、移す先が決まらないので触らずに数える。
 *
 * backend の結びつけ直し (setSlackLink) と同じ2つのドキュメントを読み書きするので、updateDocuments ではなく
 * 1人ずつトランザクションで移す。classmates だけを条件付きで書くと、外した直後の人の結びつけを古い値で作り直す
 */
export const migrate: Migration = async ({ firestore, apply }) => {
  const counts: Record<"scanned" | "matched" | Outcome, number> = {
    scanned: 0,
    matched: 0,
    moved: 0,
    superseded: 0,
    dropped: 0,
    invalid: 0,
  };
  const linkRef = (memberId: string) =>
    firestore.collection("member_links").doc(`slack_${memberId}`);

  const dryRun = async (doc: QueryDocumentSnapshot) =>
    decide(doc, (await linkRef(doc.id).get()).exists);

  const move = (doc: QueryDocumentSnapshot) =>
    firestore.runTransaction(async (tx) => {
      const [member, link] = await Promise.all([
        tx.get(doc.ref),
        tx.get(linkRef(doc.id)),
      ]);
      if (member.get("slackUserId") === undefined) return undefined;
      const outcome = decide(member, link.exists);
      if (outcome === "invalid") return outcome;
      tx.update(member.ref, { slackUserId: FieldValue.delete() });
      if (outcome === "moved") {
        tx.create(link.ref, {
          group_id: member.get("group_id") as string,
          member_id: member.id,
          provider: "slack",
          external_id: member.get("slackUserId") as string,
        });
      }
      return outcome;
    });

  let last: QueryDocumentSnapshot | undefined;
  for (;;) {
    let page = firestore
      .collection("classmates")
      .orderBy(FieldPath.documentId())
      .limit(PAGE_SIZE);
    if (last !== undefined) page = page.startAfter(last);
    const { docs } = await page.get();

    for (const doc of docs) {
      counts.scanned++;
      if (doc.get("slackUserId") === undefined) continue;
      counts.matched++;
      const outcome = await (apply ? move(doc) : dryRun(doc));
      if (outcome !== undefined) counts[outcome]++;
    }

    if (docs.length < PAGE_SIZE) break;
    last = docs.at(-1);
  }
  return counts;
};
