import { z } from "zod";

export const municipalitySchema = z
  .object({
    code: z.string().meta({ description: "全国地方公共団体コード (6桁)" }),
    prefecture: z.string().meta({ description: "都道府県名" }),
    name: z.string().meta({
      description:
        "市区町村名。同じ都道府県に同じ名前があれば郡名を前に付ける (古宇郡泊村など)",
    }),
  })
  .meta({
    $id: "Municipality",
    description: "天気の地点に選べる市区町村",
  });

export const municipalitiesSchema = z
  .object({
    items: z
      .array(municipalitySchema)
      .meta({ description: "全国地方公共団体コードの順" }),
  })
  .meta({
    $id: "Municipalities",
    description: "天気の地点に選べる市区町村の一覧",
  });
