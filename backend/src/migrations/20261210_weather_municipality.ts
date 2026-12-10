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

/**
 * 天気の地点に市区町村を持たないグループに、今の緯度経度にいちばん近い市区町村を入れ、
 * 緯度経度もその市区町村の点にそろえる。
 */
export const migrate: Migration = async (ctx) => {
  const counts = await updateDocuments(
    ctx,
    ctx.firestore.collection("groups"),
    (doc) => {
      const point = doc.get("weather_point") as
        | { lat: number; lon: number; municipality?: unknown }
        | undefined;
      if (point === undefined || point.municipality !== undefined) {
        return undefined;
      }
      const municipality = nearestMunicipality(point.lat, point.lon);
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
  return counts;
};
