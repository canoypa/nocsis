// 天気の地点に選べる市区町村の一覧 (src/data/municipalities.json) を作り直す。
//
//   pnpm run generate-municipalities
//
// 市区町村は総務省の全国地方公共団体コードの一覧から取る。
// 座標は令和2年国勢調査の人口重心を使う。人口重心の無い市区町村は、
// 国土数値情報の行政区域のいちばん広い面の中で、境界から最も遠い点を使う。
// 同じ都道府県に同じ名前の市区町村があれば、行政区域の郡名を前に付けて見分ける。
import { writeFile } from "node:fs/promises";

import { strFromU8, unzipSync } from "fflate";
import polylabel from "polylabel";
import readExcelFile from "read-excel-file/node";

import type { Municipality } from "../src/services/municipality_service.js";

// 総務省の一覧のページ https://www.soumu.go.jp/denshijiti/code.html の「都道府県コード及び市区町村コード」の Excel ファイル。
// 更新されると URL が変わるので、ページから新しい URL を拾って書き換える。
const MUNICIPALITY_CODES_URL =
  "https://www.soumu.go.jp/main_content/000925835.xlsx";
// 統計局 https://www.stat.go.jp/data/kokusei/topics/topi135.html の市区町村別の人口重心 (10進法) の Excel ファイル。
const POPULATION_CENTERS_URL =
  "https://www.stat.go.jp/data/kokusei/topics/zuhyou/topics135_10.xlsx";
// 国土数値情報 行政区域データ https://nlftp.mlit.go.jp/ksj/gml/datalist/KsjTmplt-N03-2025.html の都道府県ごとのファイル。
const ADMINISTRATIVE_AREAS_FILE = (prefectureCode: string) =>
  `N03-20250101_${prefectureCode}`;
const ADMINISTRATIVE_AREAS_URL = (prefectureCode: string) =>
  `https://nlftp.mlit.go.jp/ksj/gml/data/N03/N03-2025/${ADMINISTRATIVE_AREAS_FILE(prefectureCode)}_GML.zip`;
const OUTPUT_PATH = new URL("../src/data/municipalities.json", import.meta.url);

// 境界から最も遠い点を探す細かさ (度)。およそ 10m
const INTERIOR_POINT_PRECISION = 0.0001;

type Coordinates = { latitude: number; longitude: number };
type Ring = [number, number][];
type AdministrativeArea = { county: string | null; polygons: Ring[][] };

const DOWNLOAD_TIMEOUT_MS = 120_000;
const DOWNLOAD_ATTEMPTS = 3;

// 途中で切れたファイルは開くときに分かるので、開けるまで取り直す
async function download<T>(
  url: string,
  open: (body: Buffer) => T | Promise<T>,
) {
  for (let attempt = 1; ; attempt++) {
    try {
      const response = await fetch(url, {
        signal: AbortSignal.timeout(DOWNLOAD_TIMEOUT_MS),
      });
      if (!response.ok) {
        throw new Error(`status ${response.status}`);
      }
      return await open(Buffer.from(await response.arrayBuffer()));
    } catch (error) {
      if (attempt === DOWNLOAD_ATTEMPTS) {
        throw new Error(`${url} を取れませんでした`, { cause: error });
      }
    }
  }
}

// 全国地方公共団体コードの先頭5桁。6桁目は検査数字
const areaCode = (code: unknown) => String(code).padStart(6, "0").slice(0, 5);

async function readMunicipalities() {
  // 1枚目が今の団体で、1行目は見出し。市区町村名が空の行は都道府県
  const [current] = await download(MUNICIPALITY_CODES_URL, (body) =>
    readExcelFile(body),
  );
  return current.data.slice(1).flatMap(([code, prefecture, name]) =>
    typeof name === "string"
      ? [
          {
            code: String(code).padStart(6, "0"),
            prefecture: String(prefecture),
            name,
          },
        ]
      : [],
  );
}

async function readPopulationCenters() {
  // 全国と都道府県ごとのシートがあり、どれも2行目までが見出し。
  // 列は5桁のコード、名称、経度、緯度。人口の無い市区町村は経度と緯度が空
  const sheets = await download(POPULATION_CENTERS_URL, (body) =>
    readExcelFile(body),
  );
  const centers = new Map<string, Coordinates>();
  for (const { data } of sheets) {
    for (const [code, , longitude, latitude] of data.slice(2)) {
      if (typeof longitude === "number" && typeof latitude === "number") {
        centers.set(String(code), { latitude, longitude });
      }
    }
  }
  return centers;
}

async function readAdministrativeAreas(prefectureCode: string) {
  // 北海道には振興局ごとの GeoJSON もあるので、市区町村の方を名前で選ぶ
  const fileName = `${ADMINISTRATIVE_AREAS_FILE(prefectureCode)}.geojson`;
  const geoJson = await download(
    ADMINISTRATIVE_AREAS_URL(prefectureCode),
    (body) => {
      const file = unzipSync(body, { filter: ({ name }) => name === fileName })[
        fileName
      ];
      if (file === undefined) {
        throw new Error(`${fileName} がありません`);
      }
      return strFromU8(file);
    },
  );
  const { features } = JSON.parse(geoJson) as {
    features: {
      properties: { N03_003: string | null; N03_007: string | null };
      geometry: { type: string; coordinates: Ring[] };
    }[];
  };
  const areas = new Map<string, AdministrativeArea>();
  for (const { properties, geometry } of features) {
    // 所属の決まっていない地域はコードが空
    if (properties.N03_007 === null) continue;
    if (geometry.type !== "Polygon") {
      throw new Error(
        `${properties.N03_007} の形が Polygon でなく ${geometry.type} です`,
      );
    }
    const area = areas.get(properties.N03_007) ?? {
      county: properties.N03_003,
      polygons: [],
    };
    area.polygons.push(geometry.coordinates);
    areas.set(properties.N03_007, area);
  }
  return areas;
}

// 外周の面積 (経緯度のまま)。どの面がいちばん広いかを比べるだけに使う
function ringArea(ring: Ring) {
  let area = 0;
  for (const [index, [x1, y1]] of ring.entries()) {
    const [x2, y2] = ring[(index + 1) % ring.length];
    area += x1 * y2 - x2 * y1;
  }
  return Math.abs(area) / 2;
}

function interiorPoint({ polygons }: AdministrativeArea): Coordinates {
  const largest = polygons.reduce((a, b) =>
    ringArea(a[0]) >= ringArea(b[0]) ? a : b,
  );
  const [longitude, latitude] = polylabel(largest, INTERIOR_POINT_PRECISION);
  // 人口重心の表と同じ小数6桁 (およそ 10cm) にそろえる
  const round = (degree: number) => Math.round(degree * 1e6) / 1e6;
  return { latitude: round(latitude), longitude: round(longitude) };
}

const municipalities = await readMunicipalities();
const populationCenters = await readPopulationCenters();

const nameCounts = new Map<string, number>();
for (const { prefecture, name } of municipalities) {
  const key = `${prefecture}${name}`;
  nameCounts.set(key, (nameCounts.get(key) ?? 0) + 1);
}
const hasSameName = ({
  prefecture,
  name,
}: {
  prefecture: string;
  name: string;
}) => (nameCounts.get(`${prefecture}${name}`) ?? 0) > 1;

// 行政区域のデータは大きいので、要る都道府県のぶんだけ取る
const neededPrefectures = new Set(
  municipalities
    .filter(
      (municipality) =>
        !populationCenters.has(areaCode(municipality.code)) ||
        hasSameName(municipality),
    )
    .map(({ code }) => code.slice(0, 2)),
);
const administrativeAreas = new Map<string, AdministrativeArea>();
for (const prefectureCode of neededPrefectures) {
  for (const [code, area] of await readAdministrativeAreas(prefectureCode)) {
    administrativeAreas.set(code, area);
  }
}

const results: Municipality[] = [];
const unlocated: string[] = [];
for (const municipality of municipalities) {
  const code = areaCode(municipality.code);
  const area = administrativeAreas.get(code);
  const coordinates =
    populationCenters.get(code) ??
    (area === undefined ? undefined : interiorPoint(area));
  if (coordinates === undefined) {
    unlocated.push(
      `${municipality.code} ${municipality.prefecture}${municipality.name}`,
    );
    continue;
  }
  const county = hasSameName(municipality) ? (area?.county ?? "") : "";
  results.push({
    ...municipality,
    name: `${county}${municipality.name}`,
    latitude: coordinates.latitude,
    longitude: coordinates.longitude,
  });
}

if (unlocated.length > 0) {
  console.error(
    `座標を決められない市区町村があります:\n${unlocated.join("\n")}`,
  );
  process.exit(1);
}

const names = results.map(({ prefecture, name }) => `${prefecture}${name}`);
const duplicated = names.filter((name, index) => names.indexOf(name) !== index);
if (duplicated.length > 0) {
  console.error(`同じ都道府県に同じ名前の市区町村があります: ${duplicated}`);
  process.exit(1);
}

await writeFile(OUTPUT_PATH, `${JSON.stringify(results, null, 2)}\n`);
console.log(`${results.length} 件を書きました`);
