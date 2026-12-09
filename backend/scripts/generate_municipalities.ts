// 天気の地点に選べる市区町村の一覧 (src/data/municipalities.json) を作り直す。
//
//   pnpm run generate-municipalities
//
// 市区町村は総務省の全国地方公共団体コードの一覧から、座標は国土地理院の地名検索から取る。
// 座標は国土地理院の逆ジオコーダでその市区町村の中にあると確かめた点だけを使う。
// 政令指定都市の中の点は区のコードが返るので、総務省の一覧の区から市に読み替える。
import { writeFile } from "node:fs/promises";
import { setTimeout } from "node:timers/promises";

import readExcelFile from "read-excel-file/node";

import type { Municipality } from "../src/services/municipality_service.js";

// 総務省の一覧のページ https://www.soumu.go.jp/denshijiti/code.html の「都道府県コード及び市区町村コード」の Excel ファイル。
// 更新されると URL が変わるので、ページから新しい URL を拾って書き換える。
const MUNICIPALITY_CODES_URL =
  "https://www.soumu.go.jp/main_content/000925835.xlsx";
const ADDRESS_SEARCH_URL =
  "https://msearch.gsi.go.jp/address-search/AddressSearch";
const REVERSE_GEOCODER_URL =
  "https://mreversegeocoder.gsi.go.jp/reverse-geocoder/LonLatToAddress";
const OUTPUT_PATH = new URL("../src/data/municipalities.json", import.meta.url);

// 北方領土の6村。日本が治めておらず学校もないので選べるようにしない。古宇郡の泊村と同じ名前の泊村がある
const NORTHERN_TERRITORIES_VILLAGES = new Set([
  "016951",
  "016969",
  "016977",
  "016985",
  "016993",
  "017001",
]);

const REQUEST_INTERVAL_MS = 100;
const REQUEST_TIMEOUT_MS = 20_000;

type Place = { title: string; latitude: number; longitude: number };

async function fetchJson(url: URL): Promise<unknown> {
  for (let attempt = 1; ; attempt++) {
    await setTimeout(REQUEST_INTERVAL_MS);
    const response = await fetch(url, {
      signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS),
    }).catch((error: unknown) => error);
    if (response instanceof Response && response.ok) {
      const body = await response.json().catch(() => undefined);
      if (body !== undefined) {
        return body;
      }
    }
    if (attempt === 3) {
      throw new Error(`${url} を取れませんでした: ${String(response)}`);
    }
  }
}

// 全国地方公共団体コードの先頭5桁。6桁目は検査数字
const areaCode = (code: unknown) => String(code).padStart(6, "0").slice(0, 5);

async function readMunicipalityCodes() {
  const response = await fetch(MUNICIPALITY_CODES_URL);
  if (!response.ok) {
    throw new Error(`総務省の一覧を取れませんでした: ${response.status}`);
  }
  // 1枚目は今の団体、2枚目は政令指定都市とその区で、市の行の後に区の行が続く。
  // どちらも1行目は見出し。1枚目の市区町村名が空の行は都道府県
  const [current, designatedCities] = await readExcelFile(
    Buffer.from(await response.arrayBuffer()),
  );
  const municipalities = current.data
    .slice(1)
    .flatMap(([code, prefecture, name]) =>
      typeof name === "string" &&
      !NORTHERN_TERRITORIES_VILLAGES.has(String(code).padStart(6, "0"))
        ? [
            {
              code: String(code).padStart(6, "0"),
              prefecture: String(prefecture),
              name,
            },
          ]
        : [],
    );

  const municipalityCodes = new Set(
    municipalities.map(({ code }) => areaCode(code)),
  );
  const cityOfWard = new Map<string, string>();
  let city = "";
  for (const [code] of designatedCities.data.slice(1)) {
    if (municipalityCodes.has(areaCode(code))) {
      city = areaCode(code);
    } else {
      cityOfWard.set(areaCode(code), city);
    }
  }

  return { municipalities, cityOfWard };
}

async function searchPlaces(name: string): Promise<Place[]> {
  const url = new URL(ADDRESS_SEARCH_URL);
  url.searchParams.set("q", name);
  const results = (await fetchJson(url)) as {
    geometry: { coordinates: [number, number] };
    properties: { title: string };
  }[];
  return results.map(({ geometry, properties }) => ({
    title: properties.title,
    latitude: geometry.coordinates[1],
    longitude: geometry.coordinates[0],
  }));
}

async function areaCodeAt(place: Place): Promise<string> {
  const url = new URL(REVERSE_GEOCODER_URL);
  url.searchParams.set("lat", String(place.latitude));
  url.searchParams.set("lon", String(place.longitude));
  const { results } = (await fetchJson(url)) as {
    results?: { muniCd: string };
  };
  return results?.muniCd.padStart(5, "0") ?? "";
}

// 地名検索は施設や町名も返す。市区町村そのものか、その役所・役場の点だけを候補にする。
// 市区町村そのものの題は「東京都府中市」「宮城県亘理郡亘理町」「東京都三宅島三宅村」のように前が付く
function isMunicipalityOrOffice(title: string, name: string) {
  return (
    title.endsWith(name) || title === `${name}役所` || title === `${name}役場`
  );
}

function candidateRank(
  title: string,
  municipality: { prefecture: string; name: string },
) {
  if (title === `${municipality.prefecture}${municipality.name}`) return 0;
  if (title.endsWith("役所") || title.endsWith("役場")) return 1;
  return 2;
}

async function locate(
  municipality: { code: string; prefecture: string; name: string },
  cityOfWard: Map<string, string>,
): Promise<Place | undefined> {
  const candidates = (await searchPlaces(municipality.name))
    .filter((place) => isMunicipalityOrOffice(place.title, municipality.name))
    .toSorted(
      (a, b) =>
        candidateRank(a.title, municipality) -
        candidateRank(b.title, municipality),
    );
  for (const place of candidates) {
    const code = await areaCodeAt(place);
    if ((cityOfWard.get(code) ?? code) === areaCode(municipality.code)) {
      return place;
    }
  }
  return undefined;
}

const municipalities: Municipality[] = [];
const unlocated: string[] = [];
const { municipalities: codes, cityOfWard } = await readMunicipalityCodes();
for (const [index, municipality] of codes.entries()) {
  if (index % 100 === 0) {
    console.log(`${index} / ${codes.length}`);
  }
  const place = await locate(municipality, cityOfWard);
  if (place === undefined) {
    unlocated.push(
      `${municipality.code} ${municipality.prefecture}${municipality.name}`,
    );
    continue;
  }
  municipalities.push({
    ...municipality,
    latitude: place.latitude,
    longitude: place.longitude,
  });
}

const names = municipalities.map(
  ({ prefecture, name }) => `${prefecture}${name}`,
);
const duplicated = names.filter((name, index) => names.indexOf(name) !== index);
if (duplicated.length > 0) {
  console.error(`同じ都道府県に同じ名前の市区町村があります: ${duplicated}`);
  process.exit(1);
}

if (unlocated.length > 0) {
  console.error(
    `座標を決められない市区町村があります:\n${unlocated.join("\n")}`,
  );
  process.exit(1);
}

await writeFile(OUTPUT_PATH, `${JSON.stringify(municipalities, null, 2)}\n`);
console.log(`${municipalities.length} 件を書きました`);
