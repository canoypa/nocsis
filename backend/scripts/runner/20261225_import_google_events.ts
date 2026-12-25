import { createHash } from "node:crypto";

import type { calendar_v3 as CalendarV3 } from "@googleapis/calendar";

import { collection } from "../../src/firestore/collection.js";
import { events, groups } from "../../src/firestore/schema.js";
import {
  EventTooLargeError,
  toStored,
} from "../../src/services/event_service.js";
import { fetchGoogleCalendarEvents } from "../../src/services/google_calendar_service.js";
import { convertGoogleEvents } from "../../src/services/google_event_conversion.js";
import type { RunnerTask } from "../lib/runner_task.js";

const PREFIX = "google-";
const WRITES_AT_ONCE = 50;

// 流し直したときに同じドキュメントへ書く。Google カレンダーの ID は、イベントの ID に使えない _ を含むことがある
const documentId = (googleId: string): string =>
  `${PREFIX}${createHash("sha256").update(googleId).digest("hex")}`;

const fetchAll = async (
  calendarId: string,
): Promise<CalendarV3.Schema$Event[]> => {
  const items: CalendarV3.Schema$Event[] = [];
  let pageToken: string | undefined;
  do {
    const page = await fetchGoogleCalendarEvents(calendarId, {
      singleEvents: false,
      maxResults: 2500,
      pageToken,
    });
    // 空き時間だけの共有では、名前の無いイベントが返る
    if (!["reader", "writer", "owner"].includes(page.accessRole ?? "")) {
      throw new Error(`カレンダーの共有が ${page.accessRole} になっている`);
    }
    items.push(...(page.items ?? []));
    pageToken = page.nextPageToken ?? undefined;
  } while (pageToken);
  return items;
};

/**
 * 各グループの Google カレンダーのイベントを、過去のものも含めて Nocsis に取り込む。流し直すと、前に取り込んだ分を
 * 今の Google カレンダーに合わせ、Google カレンダーで消えたものは消す。Nocsis で追加したイベントには触れない。
 * 取り込んだイベントを Nocsis で変え始めた後に流すと、変えた分が戻るか二重になる。
 *
 * events-reader になりすましてカレンダーを読むので、流す人に、そのサービスアカウントの
 * roles/iam.serviceAccountTokenCreator が要る
 */
export const run: RunnerTask = async ({ apply }) => {
  const counts = {
    groups: 0,
    failed: 0,
    matched: 0,
    unsupported: 0,
    written: 0,
    deleted: 0,
  };

  for (const group of (await collection(groups).get()).docs) {
    let label = group.id;
    let items: CalendarV3.Schema$Event[];
    try {
      const { name, events_calendar_id: calendarId } = group.data();
      label = `${name} (${group.id})`;
      items = await fetchAll(calendarId);
    } catch (err) {
      counts.failed++;
      console.error(`${label}: 読めないので取り込まない`, err);
      continue;
    }
    const { converted, unsupported } = convertGoogleEvents(items);
    const target = collection(events, { groupId: group.id });
    const writes = converted.flatMap(({ id, event }) => {
      try {
        return [{ ref: target.doc(documentId(id)), data: toStored(event) }];
      } catch (err) {
        if (!(err instanceof EventTooLargeError)) throw err;
        const reason = `1回だけの変更が多すぎる: ${err.message}`;
        unsupported.push({ id, title: event.title, reason });
        return [];
      }
    });

    const kept = new Set([
      ...writes.map(({ ref }) => ref.id),
      // 表せないイベントも Google カレンダーにはあるので、前に取り込んだ分を消さない
      ...unsupported.map(({ id }) => documentId(id)),
    ]);
    const stale = (await target.listDocuments()).filter(
      (ref) => ref.id.startsWith(PREFIX) && !kept.has(ref.id),
    );

    console.info(
      `${label}: ${writes.length}件を取り込み、${stale.length}件を消す。取り込めないのは${unsupported.length}件`,
    );
    for (const { title, reason } of unsupported) {
      console.warn(`  取り込めない: ${title} (${reason})`);
    }
    counts.groups++;
    counts.matched += writes.length;
    counts.unsupported += unsupported.length;
    if (!apply) continue;

    const operations = [
      ...writes.map(
        ({ ref, data }) =>
          () =>
            ref.set(data),
      ),
      ...stale.map((ref) => () => ref.delete()),
    ];
    for (let i = 0; i < operations.length; i += WRITES_AT_ONCE) {
      await Promise.all(
        operations.slice(i, i + WRITES_AT_ONCE).map((operate) => operate()),
      );
    }
    counts.written += writes.length;
    counts.deleted += stale.length;
  }
  return counts;
};
