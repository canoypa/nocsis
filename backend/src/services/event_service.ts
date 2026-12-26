import { Timestamp, type Transaction } from "firebase-admin/firestore";
import { DateTime } from "luxon";

import { firestore } from "../clients/firebase.js";
import { AppConfig } from "../config/app_config.js";
import { type Doc, collection } from "../firestore/collection.js";
import { events } from "../firestore/schema.js";
import { dateOf, instantOf } from "../utils/event_time.js";
import {
  type EventContent,
  type EventSeries,
  cancelOn,
  changeAll,
  changeOn,
  contentOf,
  endOfSeries,
  instanceOn,
  instancesIn,
  isEmpty,
  nextInstances,
  overlaps,
  splitAt,
  startSeries,
} from "./event_series.js";

export class EventNotFoundError extends Error {}

/** 繰り返すイベントの1回だけは、繰り返しを変えられない */
export class SingleRecurrenceError extends Error {}

/** 1回だけの変更が多く、1つのイベントに保存できる大きさを超えた */
export class EventTooLargeError extends Error {}

// Firestore の1ドキュメントの上限 (1 MiB) から、項目名などの分を空けた大きさ
const MAX_OVERRIDES_BYTES = 900_000;

export type EventInput = EventContent & { recurrence?: string };

/** イベントの1回。繰り返すイベントでは、回ごとに ID が違う */
export type EventInstance = EventInput & { id: string };

/** 繰り返すイベントの、どこまでに当てるか (この回だけ / これ以降 / すべて) */
export type EventScope = "this" | "following" | "all";

type StoredEvent = Doc<typeof events>;

const eventsOf = (groupId: string) => collection(events, { groupId });

const NEVER_ENDS = Timestamp.fromDate(new Date("9999-12-31T00:00:00Z"));

const isSeries = <Event extends EventInput>(
  event: Event,
): event is Event & EventSeries => event.recurrence !== undefined;

/** 保存する形にする。1件の大きさの上限を超えるときは EventTooLargeError */
export const toStored = (event: EventInput | EventSeries): StoredEvent => {
  if (!isSeries(event)) {
    return {
      ...contentOf(event),
      ends_at: Timestamp.fromDate(instantOf(event.end).toJSDate()),
    };
  }
  const { recurrence, overrides } = event;
  if (
    overrides &&
    Buffer.byteLength(JSON.stringify(overrides)) > MAX_OVERRIDES_BYTES
  ) {
    throw new EventTooLargeError(`${overrides.length} overrides`);
  }
  const end = endOfSeries(event);
  return {
    ...contentOf(event),
    recurrence,
    ...(overrides === undefined ? {} : { overrides }),
    ends_at: end === undefined ? NEVER_ENDS : Timestamp.fromDate(end),
  };
};

const instanceId = (eventId: string, date: string) =>
  `${eventId}_${date.replaceAll("-", "")}`;

/** 繰り返すイベントの回の ID を、イベントの ID と、繰り返しどおりなら始まる日に分ける */
const parseInstanceId = (id: string): { eventId: string; date?: string } => {
  const [, eventId, day] = /^([^/_]+)(?:_(\d{8}))?$/.exec(id) ?? [];
  const date = day && DateTime.fromFormat(day, "yyyyMMdd").toISODate();
  if (!eventId || date === null) {
    throw new EventNotFoundError(`${id} is not an event ID`);
  }
  return { eventId, date };
};

const seriesInstance = (
  eventId: string,
  series: EventSeries,
  date: string,
): EventInstance | undefined => {
  const content = instanceOn(series, date);
  return (
    content && {
      ...content,
      id: instanceId(eventId, date),
      recurrence: series.recurrence,
    }
  );
};

const firstInstance = (eventId: string, event: EventInput): EventInstance =>
  isSeries(event)
    ? {
        ...contentOf(event),
        id: instanceId(eventId, dateOf(event.start)),
        recurrence: event.recurrence,
      }
    : { ...contentOf(event), id: eventId };

type Found = { eventId: string; instance: EventInstance } & (
  | { series: EventSeries; date: string }
  | { series?: undefined }
);

const find = async (
  groupId: string,
  id: string,
  tx: Transaction,
): Promise<Found> => {
  const { eventId, date } = parseInstanceId(id);
  const event = (await tx.get(eventsOf(groupId).doc(eventId))).data();
  if (event !== undefined) {
    if (date === undefined && !isSeries(event)) {
      return { eventId, instance: { ...contentOf(event), id } };
    }
    if (date !== undefined && isSeries(event)) {
      const instance = seriesInstance(eventId, event, date);
      if (instance) return { eventId, instance, series: event, date };
    }
  }
  throw new EventNotFoundError(`event ${id} does not exist`);
};

export const getEvent = (groupId: string, id: string): Promise<EventInstance> =>
  firestore.runTransaction(
    async (tx) => (await find(groupId, id, tx)).instance,
    { readOnly: true },
  );

const toInstance = (
  eventId: string,
  { recurrence }: EventSeries,
  { date, content }: { date: string; content: EventContent },
): EventInstance => ({
  ...content,
  id: instanceId(eventId, date),
  recurrence,
});

const instancesOf = (
  eventId: string,
  event: StoredEvent,
  from: DateTime,
  to: DateTime,
): EventInstance[] => {
  if (!isSeries(event)) {
    return overlaps(event, from, to) ? [firstInstance(eventId, event)] : [];
  }
  return instancesIn(event, from, to).map((instance) =>
    toInstance(eventId, event, instance),
  );
};

const byStart = (a: EventInstance, b: EventInstance): number =>
  instantOf(a.start).toMillis() - instantOf(b.start).toMillis() ||
  a.id.localeCompare(b.id);

// イベントに付けられる最後の年の翌年。終わりのない繰り返しを、ここまでしか調べない
const LAST = DateTime.fromISO("2100-01-01", { zone: AppConfig.TIMEZONE });

/**
 * 始まりの早い順に limit 件まで。instancesUntil は、渡した日時までにかかるものを返す。
 * 終わりのない繰り返しの遠い先まで計算しないよう、足りるまで期間を延ばす
 */
const takeFirst = (
  from: DateTime,
  to: DateTime,
  limit: number,
  instancesUntil: (end: DateTime) => EventInstance[],
): EventInstance[] => {
  for (let years = 1; ; years *= 2) {
    const end = DateTime.min(from.plus({ years }), to);
    const instances = instancesUntil(end);
    if (instances.length >= limit || end >= to) {
      return instances.toSorted(byStart).slice(0, limit);
    }
  }
};

type FoundEvent = { id: string; event: StoredEvent };

const eventsEndingFrom = async (
  groupId: string,
  from: DateTime,
): Promise<FoundEvent[]> => {
  const { docs } = await eventsOf(groupId)
    .where("ends_at", ">=", Timestamp.fromDate(from.toJSDate()))
    .get();
  // 1件の不備で、ほかのイベントまで見えなくしない
  return docs.flatMap((doc) => {
    try {
      return [{ id: doc.id, event: doc.data() }];
    } catch (err) {
      console.warn(
        JSON.stringify({
          severity: "WARNING",
          message: `イベントを読めないので除きます: ${doc.ref.path}`,
          error: String(err),
        }),
      );
      return [];
    }
  });
};

const DEFAULT_LIMIT = 250;
const MAX_LIMIT = 2500;

/**
 * from から to までに少しでもかかるイベントを、始まりの早い順に limit 件 (省けば 250 件、多くても 2500 件) まで返す。
 * 繰り返すイベントは1回ずつに分ける
 */
export const listEvents = async (
  groupId: string,
  {
    from,
    to = LAST,
    limit = DEFAULT_LIMIT,
  }: { from: DateTime; to?: DateTime; limit?: number },
): Promise<EventInstance[]> => {
  const found = await eventsEndingFrom(groupId, from);
  return takeFirst(
    from,
    DateTime.min(to, LAST),
    Math.min(limit, MAX_LIMIT),
    (end) =>
      found.flatMap(({ id, event }) => instancesOf(id, event, from, end)),
  );
};

/**
 * date (YYYY-MM-DD) 以降に始まるイベントのうち、matches に合うものを、始まりの早い順に返す。
 * 繰り返すイベントは、多くても1回だけ。その回だけ変えたものを除けば、次の回だけを matches で調べる
 */
export const listNextEvents = async (
  groupId: string,
  date: string,
  matches: (event: EventContent) => boolean,
): Promise<EventInstance[]> => {
  const found = await eventsEndingFrom(groupId, instantOf({ date }));
  return found
    .flatMap(({ id, event }) => {
      const next = isSeries(event)
        ? nextInstances(event, date).map((instance) =>
            toInstance(id, event, instance),
          )
        : dateOf(event.start) >= date
          ? [firstInstance(id, event)]
          : [];
      return next.filter(matches).toSorted(byStart).slice(0, 1);
    })
    .toSorted(byStart);
};

export const createEvent = async (
  groupId: string,
  event: EventInput,
): Promise<EventInstance> => {
  const ref = eventsOf(groupId).doc();
  const created = isSeries(event) ? startSeries(event) : event;
  await ref.create(toStored(created));
  return firstInstance(ref.id, created);
};

const save = (
  tx: Transaction,
  groupId: string,
  eventId: string,
  series: EventSeries,
): void => {
  const ref = eventsOf(groupId).doc(eventId);
  // 1回も残らないイベントは、どこからも消せなくなる
  if (isEmpty(series)) tx.delete(ref);
  else tx.set(ref, toStored(series));
};

/**
 * イベントを置き換える。scope は、繰り返すイベントのどこまでを変えるか。
 * event は変えた回の新しい中身
 */
export const replaceEvent = (
  groupId: string,
  id: string,
  event: EventInput,
  scope: EventScope,
): Promise<EventInstance> =>
  firestore.runTransaction(async (tx) => {
    const found = await find(groupId, id, tx);
    const { eventId } = found;
    if (found.series === undefined) {
      const replaced = isSeries(event) ? startSeries(event) : event;
      tx.set(eventsOf(groupId).doc(eventId), toStored(replaced));
      return firstInstance(eventId, replaced);
    }
    const { series, date } = found;
    if (scope === "this") {
      if (isSeries(event)) {
        throw new SingleRecurrenceError(`${id} is a single occurrence`);
      }
      save(tx, groupId, eventId, changeOn(series, date, event));
      return {
        ...contentOf(event),
        id,
        recurrence: series.recurrence,
      };
    }

    const { before, after } =
      scope === "following"
        ? splitAt(series, date)
        : { before: undefined, after: series };
    const target = before
      ? eventsOf(groupId).doc()
      : eventsOf(groupId).doc(eventId);
    if (before) save(tx, groupId, eventId, before);
    if (!isSeries(event)) {
      tx.set(target, toStored(event));
      return firstInstance(target.id, event);
    }
    const changed = changeAll(after, date, event);
    tx.set(target, toStored(changed.series));
    return {
      ...changed.instance,
      id: instanceId(target.id, changed.date),
      recurrence: changed.series.recurrence,
    };
  });

/** イベントを消す。scope は、繰り返すイベントのどこまでを消すか */
export const deleteEvent = (
  groupId: string,
  id: string,
  scope: EventScope,
): Promise<void> =>
  firestore.runTransaction(async (tx) => {
    const found = await find(groupId, id, tx);
    const rest =
      found.series === undefined || scope === "all"
        ? undefined
        : scope === "this"
          ? cancelOn(found.series, found.date)
          : splitAt(found.series, found.date).before;
    if (rest) save(tx, groupId, found.eventId, rest);
    else tx.delete(eventsOf(groupId).doc(found.eventId));
  });
