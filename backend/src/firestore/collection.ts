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
  /** 秘匿情報。漏れると外のサービスを利用者に成りすまして操作できる値 (トークンなど)。暗号化して置く */
  secret?: true;
};

export const fieldMeta = z.registry<FieldMeta>();

export type CollectionDef<
  Path extends string = string,
  Fields extends z.ZodType<DocumentData> = z.ZodType<DocumentData>,
> = {
  /** コレクションのパス。`{名前}` は親のドキュメントの ID */
  path: Path;
  description: string;
  id: z.ZodType<string>;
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
  def: CollectionDef<string, Fields>,
): FirestoreDataConverter<z.infer<Fields>, z.infer<Fields>> => ({
  // 書くときは parse しない。serverTimestamp() などの FieldValue は、定義の Timestamp の検査を通らない
  toFirestore: <Data>(data: Data) => data,
  fromFirestore: (snapshot) => {
    const data = snapshot.data();
    const result = def.fields.safeParse(data);
    if (!result.success) {
      throw new Error(`${snapshot.ref.path} が定義と合いません`, {
        cause: result.error,
      });
    }
    // parse した値は返さない。定義にない項目が落ち、読んで書き戻すとその項目が消える
    return data as z.infer<Fields>;
  },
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
