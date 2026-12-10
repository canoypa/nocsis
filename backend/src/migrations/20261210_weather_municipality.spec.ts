import { afterEach, beforeEach, describe, expect, it } from "vitest";

import { firestore } from "../clients/firebase.js";
import { migrate } from "./20261210_weather_municipality.js";

const clear = async () => {
  const snapshot = await firestore.collection("groups").get();
  await Promise.all(snapshot.docs.map((doc) => doc.ref.delete()));
};

beforeEach(clear);
afterEach(clear);

const weatherPoint = async (id: string) =>
  (await firestore.doc(`groups/${id}`).get()).get("weather_point") as unknown;

const setagayaPoint = {
  lat: 35.642166,
  lon: 139.638761,
  municipality: { code: "131121", prefecture: "東京都", name: "世田谷区" },
};

describe("天気の地点の市区町村", () => {
  it("市区町村の無い地点に、いちばん近い市区町村を入れ、緯度経度もその点にする", async () => {
    // 世田谷区役所のあたり
    await firestore
      .doc("groups/g1")
      .set({ name: "1組", weather_point: { lat: 35.6466, lon: 139.6532 } });

    const counts = await migrate({ firestore, apply: true });

    expect(counts).toMatchObject({ scanned: 1, matched: 1, written: 1 });
    expect(await weatherPoint("g1")).toEqual(setagayaPoint);
  });

  it("市区町村を持つ地点は変えない", async () => {
    const point = {
      lat: 34.582532,
      lon: 133.22262,
      municipality: { code: "342084", prefecture: "広島県", name: "府中市" },
    };
    await firestore.doc("groups/g1").set({ name: "1組", weather_point: point });

    const counts = await migrate({ firestore, apply: true });

    expect(counts).toMatchObject({ matched: 0 });
    expect(await weatherPoint("g1")).toEqual(point);
  });

  it("流し直しても変えない", async () => {
    await firestore
      .doc("groups/g1")
      .set({ name: "1組", weather_point: { lat: 35.6466, lon: 139.6532 } });
    await migrate({ firestore, apply: true });

    const counts = await migrate({ firestore, apply: true });

    expect(counts).toMatchObject({ matched: 0 });
    expect(await weatherPoint("g1")).toEqual(setagayaPoint);
  });

  it("ドライランでは書かない", async () => {
    await firestore
      .doc("groups/g1")
      .set({ name: "1組", weather_point: { lat: 35.6466, lon: 139.6532 } });

    const counts = await migrate({ firestore, apply: false });

    expect(counts).toMatchObject({ matched: 1, written: 0 });
    expect(await weatherPoint("g1")).toEqual({ lat: 35.6466, lon: 139.6532 });
  });

  it("緯度経度として読めない地点は変えずに数える", async () => {
    await firestore.doc("groups/g1").set({ name: "1組", weather_point: null });
    await firestore
      .doc("groups/g2")
      .set({ name: "2組", weather_point: { lat: "35", lon: 139 } });

    const counts = await migrate({ firestore, apply: true });

    expect(counts).toMatchObject({ matched: 0, invalid: 2 });
    expect(await weatherPoint("g1")).toBeNull();
    expect(await weatherPoint("g2")).toEqual({ lat: "35", lon: 139 });
  });

  it("市区町村が null の地点にも入れる", async () => {
    await firestore.doc("groups/g1").set({
      name: "1組",
      weather_point: { lat: 35.6466, lon: 139.6532, municipality: null },
    });

    await migrate({ firestore, apply: true });

    expect(await weatherPoint("g1")).toEqual(setagayaPoint);
  });
});
