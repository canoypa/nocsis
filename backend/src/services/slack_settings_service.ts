import { FieldValue } from "firebase-admin/firestore";

import { firestore } from "../clients/firebase.js";
import { linksOf, membersOf } from "./slack_link_service.js";

/**
 * グループの Slack の設定 (通知のスイッチ、送り先のチャンネル、メンバーと Slack の人との結びつけ) をすべて消す。
 * どれもワークスペースの中の ID を指すので、登録を解除したら残さない
 */
export const clearSlackSettings = (groupId: string) =>
  firestore.runTransaction(async (tx) => {
    const [members, links] = await Promise.all([
      tx.get(membersOf(groupId)),
      tx.get(linksOf(groupId)),
    ]);

    for (const link of links.docs) tx.delete(link.ref);
    // 抜けた生徒は、抜けるときに消している
    for (const member of members.docs) {
      if (member.get("slackUserId") !== undefined) {
        tx.update(member.ref, { slackUserId: FieldValue.delete() });
      }
    }
    tx.update(firestore.collection("groups").doc(groupId), {
      slack_event_channel_id: "",
      dayduty_notification_enabled: false,
      event_notification_enabled: false,
    });
  });
