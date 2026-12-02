// Firestore の定義の書き方と、定義から型の付いた参照を作る collection()。定義そのものは schema.ts にある
import assert from "node:assert";

import type {
  CollectionReference,
  DocumentData,
  FirestoreDataConverter,
} from "firebase-admin/firestore";
import { z } from "zod";

import { firestore } from "../clients/firebase.js";

/**
 * 項目の説明。API のスキーマが使う z.globalRegistry には入れない
 * (z.toJSONSchema が globalRegistry の中身を api.json に書き出すため)
 */
export type FieldMeta = {
  description: string;
  /**
   * 個人情報。人を名指す値 (名前・連絡先・学校や外部のサービスが付けた番号や ID)。
   * nocsis が振った ID (Firebase Auth の uid、名簿の ID) は含めない
   */
  pii?: true;
};

export const fieldMeta = z.registry<FieldMeta>();

export type CollectionDef<
  Path extends string = string,
  Fields extends z.ZodType<DocumentData> = z.ZodType<DocumentData>,
> = {
  /** コレクションのパス。`{名前}` は親のドキュメントの ID */
  path: Path;
  description: string;
  /** ドキュメント ID に何を使うか */
  id: string;
  fields: Fields;
};

/** コレクションのドキュメントの型 */
export type Doc<Def extends CollectionDef> = z.infer<Def["fields"]>;

export const define = <
  Path extends string,
  Fields extends z.ZodType<DocumentData>,
>(
  def: CollectionDef<Path, Fields>,
) => def;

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
