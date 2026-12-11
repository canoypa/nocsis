import { FieldValue } from "firebase-admin/firestore";

import type { Migration } from "../services/migration_service.js";

/**
 * classmates に残る Slack の ID (slackUserId) を member_links に移し、classmates から消す。
 * 空文字は結びついていない印なので、移さずに消す。member_links に結びつけがある人は、
 * 読む側がそちらを優先しているので、それを残して古い値を消す。
 *
 * backend の結びつけ直し (setSlackLink) と同じドキュメントを読み書きするので、
 * updateDocuments ではなく1人ずつトランザクションで移す。外した直後の人に古い値を戻さないため。
 */
export const migrate: Migration = async ({ firestore, apply }) => {
  const counts = { scanned: 0, matched: 0, moved: 0, superseded: 0 };
  const classmates = await firestore
    .collection("classmates")
    .select("slackUserId")
    .get();

  for (const doc of classmates.docs) {
    counts.scanned++;
    if (doc.get("slackUserId") === undefined) continue;
    counts.matched++;
    if (!apply) continue;

    const outcome = await firestore.runTransaction(async (tx) => {
      const member = await tx.get(doc.ref);
      const legacy = member.get("slackUserId") as unknown;
      if (!member.exists || legacy === undefined) return undefined;

      const linkRef = firestore
        .collection("member_links")
        .doc(`slack_${member.id}`);
      const link = await tx.get(linkRef);
      tx.update(member.ref, { slackUserId: FieldValue.delete() });
      if (typeof legacy !== "string" || legacy === "") return undefined;
      if (link.exists) return "superseded" as const;
      tx.create(linkRef, {
        group_id: member.get("group_id") as string,
        member_id: member.id,
        provider: "slack",
        external_id: legacy,
      });
      return "moved" as const;
    });
    if (outcome !== undefined) counts[outcome]++;
  }
  return counts;
};
