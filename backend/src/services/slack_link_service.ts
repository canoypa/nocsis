import { firestore } from "../clients/firebase.js";
import { MEMBER_LINKS } from "./member_service.js";

/**
 * メンバーと Slack の人との結びつけ。メンバーは Slack を知らないので、ここが member_links に置く。
 * 1人に1つで、ドキュメントの ID は slack_<メンバーの ID>。
 *
 * 前は classmates の slackUserId に置いていた。移し終えるまでは両方を読み、member_links を優先する。
 */
const PROVIDER = "slack";

const linksOf = (groupId: string) =>
  firestore
    .collection(MEMBER_LINKS)
    .where("group_id", "==", groupId)
    .where("provider", "==", PROVIDER);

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
