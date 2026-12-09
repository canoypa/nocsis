import { z } from "zod";

import { countGraphemes } from "../../utils/graphemes.js";

export const memberName = z
  .string()
  .trim()
  .min(1)
  // 結合文字を重ねると、1文字に見えるまま長くできる
  .max(500)
  .refine((name) => countGraphemes(name) <= 50, "名前は50文字まで");

/** 一度に追加できる人数。1クラスの人数を十分に超える数 */
export const MEMBER_CREATE_LIMIT = 100;

/** 一度に削除できる人数。1クラスの人数を十分に超える数 */
const MEMBER_IDS_LIMIT = 500;

/** 一度に送れる移動の数。1クラスの人数を十分に超える数 */
const MEMBER_MOVES_LIMIT = 100;

export const memberSchema = z
  .object({
    id: z.string().meta({ description: "ID" }),
    number: z.int().min(1).meta({ description: "出席番号。1から並び順に振る" }),
    name: z.string().meta({ description: "名前" }),
  })
  .meta({
    $id: "Member",
    description: "グループのメンバー (生徒)。アカウントとは別に持つ",
  });

export const membersSchema = z
  .object({
    items: z.array(memberSchema).meta({ description: "出席番号の順" }),
  })
  .meta({
    $id: "Members",
    description: "グループの生徒の一覧",
  });

export const membersCreateJsonSchema = z
  .object({
    names: z.array(memberName).min(1).max(MEMBER_CREATE_LIMIT).meta({
      description:
        "名前。50文字まで。今いる生徒の後ろに、配列の先頭から順に出席番号を振って加える",
    }),
  })
  .meta({
    $id: "MembersCreateJson",
    description: "生徒の追加に使う JSON データ",
  });

export const memberPatchJsonSchema = z
  .object({
    name: memberName.meta({ description: "名前。50文字まで" }),
  })
  .meta({
    $id: "MemberPatchJson",
    description: "生徒の更新に使う JSON データ",
  });

export const memberIds = z
  .array(z.string())
  .min(1)
  .max(MEMBER_IDS_LIMIT)
  .refine((ids) => new Set(ids).size === ids.length, "ID が重なっている");

const memberMove = z
  .object({
    id: z.string().meta({ description: "動かす生徒の ID" }),
    after: z.string().nullable().optional().meta({
      description:
        "この生徒の後ろに置く。before とどちらか1つを送る。null なら先頭に置くが、外す予定なので先頭へは before で今の先頭の生徒を指す",
    }),
    before: z.string().optional().meta({
      description: "この生徒の前に置く。after とどちらか1つを送る",
    }),
  })
  .refine(
    (move) => (move.after !== undefined) !== (move.before !== undefined),
    "after と before のどちらか1つを送る",
  )
  .refine(
    ({ id, after, before }) => id !== after && id !== before,
    "自分の前後には置けない",
  )
  .meta({
    $id: "MemberMove",
    description: "生徒を1人、ほかの生徒の前か後ろへ動かす操作",
  });

export const membersOrderJsonSchema = z
  .object({
    moves: z.array(memberMove).min(1).max(MEMBER_MOVES_LIMIT).meta({
      description:
        "動かす操作。先頭から順に当て、すべて当てた並びで 1, 2, … と出席番号を振り直す",
    }),
  })
  .meta({
    $id: "MembersOrderJson",
    description: "生徒の並べ替えに使う JSON データ",
  });

export const membersDeleteJsonSchema = z
  .object({
    ids: memberIds.meta({ description: "削除する生徒の ID" }),
  })
  .meta({
    $id: "MembersDeleteJson",
    description: "生徒の削除に使う JSON データ",
  });
