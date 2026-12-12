import { firestore } from "../clients/firebase.js";
import { resultsOf } from "./notification_result_service.js";
import { linksOf } from "./slack_link_service.js";

/**
 * グループの Slack の設定 (通知のスイッチ、送り先のチャンネル、メンバーと Slack の人との結びつけ) と、通知を送った結果をすべて消す。
 * どれもワークスペースの中の ID を指すので、登録を解除したら残さない
 */
export const clearSlackSettings = (groupId: string) =>
  firestore.runTransaction(async (tx) => {
    const links = await tx.get(linksOf(groupId));
    const results = await tx.get(resultsOf(groupId));

    for (const link of links.docs) tx.delete(link.ref);
    for (const result of results.docs) tx.delete(result.ref);
    tx.update(firestore.collection("groups").doc(groupId), {
      slack_event_channel_id: "",
      dayduty_notification_enabled: false,
      event_notification_enabled: false,
    });
  });
