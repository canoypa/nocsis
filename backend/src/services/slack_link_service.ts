import { FieldValue } from "firebase-admin/firestore";

import { firestore } from "../clients/firebase.js";
import { collection } from "../firestore/collection.js";
import { classmates } from "../firestore/schema.js";
import { isEnrolled, MEMBER_LINKS } from "./member_service.js";

/**
 * メンバーと Slack の人との結びつけ。メンバーは Slack を知らないので、ここが member_links に置く。
 * 1人に1つで、ドキュメントの ID は slack_<メンバーの ID>。
 *
 * 前は classmates の slackUserId に置いていた。移し終えるまでは両方を読み、member_links を優先する。
 * 外すときは、古い置き場が残って結びつきが戻らないよう両方を消す。
 */
const PROVIDER = "slack";

const linkRef = (memberId: string) =>
  firestore.collection(MEMBER_LINKS).doc(`${PROVIDER}_${memberId}`);

/** 生徒も先生も結びつけられる。抜けた生徒は、読むときに isEnrolled で除く */
export const membersOf = (groupId: string) =>
  collection(classmates).where("group_id", "==", groupId);

export const linksOf = (groupId: string) =>
  firestore
    .collection(MEMBER_LINKS)
    .where("group_id", "==", groupId)
    .where("provider", "==", PROVIDER);

export type SlackLink = { memberId: string; slackUserId: string };

/** classmates のドキュメントごとの Slack の ID。新しい置き場を優先する */
const resolve = (
  docs: FirebaseFirestore.DocumentSnapshot[],
  links: FirebaseFirestore.QueryDocumentSnapshot[],
): Map<string, string> => {
  const linked = new Map(
    links.map((link) => [
      link.get("member_id") as string,
      link.get("external_id") as string,
    ]),
  );
  return new Map(
    docs.flatMap((doc) => {
      const legacy = doc.get("slackUserId");
      const id =
        linked.get(doc.id) ??
        (typeof legacy === "string" && legacy !== "" ? legacy : undefined);
      return id ? [[doc.id, id] as const] : [];
    }),
  );
};

/** classmates のドキュメント (生徒も先生も) を、Slack の ID に引く。結びついていない人は入らない */
export const slackUserIdsOf = async (
  groupId: string,
  docs: FirebaseFirestore.DocumentSnapshot[],
): Promise<Map<string, string>> =>
  resolve(docs, (await linksOf(groupId).get()).docs);

/** 今いるメンバー (生徒と先生) の結びつけ */
export const listSlackLinks = async (groupId: string): Promise<SlackLink[]> => {
  const [members, links] = await Promise.all([
    membersOf(groupId).get(),
    linksOf(groupId).get(),
  ]);
  const enrolled = members.docs.filter(isEnrolled);
  return [...resolve(enrolled, links.docs)].map(([memberId, slackUserId]) => ({
    memberId,
    slackUserId,
  }));
};

/**
 * メンバー (生徒か先生) に Slack の人を結びつける。null なら外す。
 * メンバーがいなければ "not_found"、ほかのメンバーが結びついている人なら "taken" を返す
 * (同じ人に通知が2回届く)
 */
export const setSlackLink = (
  groupId: string,
  memberId: string,
  slackUserId: string | null,
): Promise<SlackLink | null | "not_found" | "taken"> =>
  firestore.runTransaction(async (tx) => {
    const [members, links] = await Promise.all([
      tx.get(membersOf(groupId)),
      tx.get(linksOf(groupId)),
    ]);
    const enrolled = members.docs.filter(isEnrolled);
    if (!enrolled.some((doc) => doc.id === memberId)) return "not_found";

    const current = resolve(enrolled, links.docs);
    if (
      slackUserId !== null &&
      [...current].some(
        ([id, linked]) => id !== memberId && linked === slackUserId,
      )
    ) {
      return "taken";
    }

    // 古い置き場は、移し終えるまで消すだけにする
    tx.update(collection(classmates).doc(memberId), {
      slackUserId: FieldValue.delete(),
    });
    if (slackUserId === null) {
      tx.delete(linkRef(memberId));
      return null;
    }
    tx.set(linkRef(memberId), {
      group_id: groupId,
      member_id: memberId,
      provider: PROVIDER,
      external_id: slackUserId,
    });
    return { memberId, slackUserId };
  });
