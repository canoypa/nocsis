import { z } from "zod";

import { memberIds, memberName } from "./members.js";

export const teacherSchema = z
  .object({
    id: z.string().meta({ description: "ID" }),
    name: z.string().meta({ description: "名前" }),
  })
  .meta({
    $id: "Teacher",
    description:
      "グループの先生。日直の通知を受け取る。生徒と違い、出席番号を持たない",
  });

export const teachersSchema = z
  .object({
    items: z.array(teacherSchema).meta({ description: "名前の順" }),
  })
  .meta({
    $id: "Teachers",
    description: "グループの先生の一覧",
  });

export const teacherCreateJsonSchema = z
  .object({
    name: memberName.meta({ description: "名前。50文字まで" }),
  })
  .meta({
    $id: "TeacherCreateJson",
    description: "先生の追加に使う JSON データ",
  });

export const teacherPatchJsonSchema = z
  .object({
    name: memberName.meta({ description: "名前。50文字まで" }),
  })
  .meta({
    $id: "TeacherPatchJson",
    description: "先生の更新に使う JSON データ",
  });

export const teachersDeleteJsonSchema = z
  .object({
    ids: memberIds.meta({ description: "削除する先生の ID" }),
  })
  .meta({
    $id: "TeachersDeleteJson",
    description: "先生の削除に使う JSON データ",
  });
