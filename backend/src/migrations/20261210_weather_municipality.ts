import { z } from "zod";

import {
  type Migration,
  updateDocuments,
} from "../services/migration_service.js";
import {
  type Municipality,
  municipalities,
} from "../services/municipality_service.js";

// 経度の1度は緯度が高いほど短いので、比べる前に cos(緯度) を掛けて南北と同じ長さにそろえる
function squaredDistance(
  lat: number,
  lon: number,
  municipality: Municipality,
): number {
  const latDiff = municipality.latitude - lat;
  const lonDiff =
    (municipality.longitude - lon) * Math.cos((lat * Math.PI) / 180);
  return latDiff * latDiff + lonDiff * lonDiff;
}

function nearestMunicipality(lat: number, lon: number): Municipality {
  return municipalities.reduce((nearest, municipality) =>
    squaredDistance(lat, lon, municipality) < squaredDistance(lat, lon, nearest)
      ? municipality
      : nearest,
  );
}

// 緯度経度として読めない地点は、どの市区町村にも当てずに数えるだけにする
const currentPoint = z.object({
  lat: z.number().min(-90).max(90),
  lon: z.number().min(-180).max(180),
  municipality: z.unknown().optional(),
});

/**
 * 天気の地点に市区町村を持たないグループに、今の緯度経度にいちばん近い市区町村を入れ、
 * 緯度経度もその市区町村の点にそろえる。
 */
export const migrate: Migration = async (ctx) => {
  let invalid = 0;
  const counts = await updateDocuments(
    ctx,
    ctx.firestore.collection("groups"),
    (doc) => {
      const point = currentPoint.safeParse(doc.get("weather_point"));
      if (!point.success) {
        invalid++;
        return undefined;
      }
      if (point.data.municipality != null) return undefined;
      const municipality = nearestMunicipality(point.data.lat, point.data.lon);
      return {
        weather_point: {
          lat: municipality.latitude,
          lon: municipality.longitude,
          municipality: {
            code: municipality.code,
            prefecture: municipality.prefecture,
            name: municipality.name,
          },
        },
      };
    },
  );
  return { ...counts, invalid };
};
