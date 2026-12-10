import municipalitiesJson from "../data/municipalities.json" with { type: "json" };

export type Municipality = {
  code: string;
  prefecture: string;
  name: string;
  latitude: number;
  longitude: number;
};

export const municipalities: readonly Municipality[] = municipalitiesJson;

const municipalitiesByCode = new Map(
  municipalities.map((municipality) => [municipality.code, municipality]),
);

export function findMunicipality(code: string): Municipality | undefined {
  return municipalitiesByCode.get(code);
}
