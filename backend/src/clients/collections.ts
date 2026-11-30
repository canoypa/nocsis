import assert from "node:assert";

import type {
  CollectionReference,
  DocumentData,
  FirestoreDataConverter,
} from "firebase-admin/firestore";
import type { z } from "zod";

import type { CollectionDef } from "../schema/firestore.js";
import { firestore } from "./firebase.js";

/** パスの `{名前}` を取り出す */
type Params<Path extends string> =
  Path extends `${string}{${infer Name}}${infer Rest}`
    ? Name | Params<Rest>
    : never;

// パスが string まで広がった定義では、要る ID が型から分からないので、params を求める
type ParamsArg<Path extends string> = string extends Path
  ? [params: Record<string, string>]
  : [Params<Path>] extends [never]
    ? []
    : [params: Record<Params<Path>, string>];

/**
 * 定義の型で読み書きする converter。collection() を使えないとき (別の Firestore に繋ぐとき) に使う
 *
 * 読むときに定義で検査しない。本番のドキュメントがすべて定義どおりかを確かめておらず、
 * 1件の古い形で一覧ごと失敗させたくない。壊れた行に備えている読み手は、今までどおり自分で確かめる
 */
export const converter = <Fields extends z.ZodType<DocumentData>>(
  _def: CollectionDef<string, Fields>,
): FirestoreDataConverter<z.infer<Fields>, z.infer<Fields>> => ({
  toFirestore: <Data>(data: Data) => data,
  fromFirestore: (snapshot) => snapshot.data() as z.infer<Fields>,
});

/**
 * 定義から、型の付いたコレクションの参照を作る。
 * パスの `{名前}` は、親のドキュメントの ID を params から埋める
 */
export const collection = <
  Path extends string,
  Fields extends z.ZodType<DocumentData>,
>(
  def: CollectionDef<Path, Fields>,
  ...[params]: ParamsArg<Path>
): CollectionReference<z.infer<Fields>, z.infer<Fields>> => {
  const ids: Record<string, string> = params ?? {};
  const [first, ...rest] = def.path.split("/");
  let ref: CollectionReference = firestore.collection(first);
  for (let i = 0; i < rest.length; i += 2) {
    const name = rest[i].slice(1, -1);
    const id = ids[name];
    assert(id, `${def.path} の ${name} がありません`);
    ref = ref.doc(id).collection(rest[i + 1]);
  }

  return ref.withConverter(converter(def));
};
