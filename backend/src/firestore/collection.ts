import assert from "node:assert";

import type {
  CollectionReference,
  DocumentData,
  FirestoreDataConverter,
} from "firebase-admin/firestore";
import { z } from "zod";

import { firestore } from "../clients/firebase.js";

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

export type Doc<Def extends CollectionDef> = z.infer<Def["fields"]>;

export const define = <
  Path extends string,
  Fields extends z.ZodType<DocumentData>,
>(
  def: CollectionDef<Path, Fields>,
) => def;

type Params<Path extends string> =
  Path extends `${string}{${infer Name}}${infer Rest}`
    ? Name | Params<Rest>
    : never;

type ParamsArg<Path extends string> = string extends Path
  ? [params: Record<string, string>]
  : [Params<Path>] extends [never]
    ? []
    : [params: Record<Params<Path>, string>];

export const converter = <Fields extends z.ZodType<DocumentData>>(
  _def: CollectionDef<string, Fields>,
): FirestoreDataConverter<z.infer<Fields>, z.infer<Fields>> => ({
  toFirestore: <Data>(data: Data) => data,
  // _def.fields.parse() を通さない。本番のドキュメントが定義どおりかを確かめておらず、
  // 形の違う1件があると、そのコレクションを読む処理ごと失敗する
  fromFirestore: (snapshot) => snapshot.data() as z.infer<Fields>,
});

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
