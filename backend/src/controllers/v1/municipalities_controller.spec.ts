import type { UserRecord } from "firebase-admin/auth";
import { afterAll, beforeAll, describe, expect, it } from "vitest";

import { type LoginResult, login } from "../../../tests/helpers/users.js";
import { auth } from "../../clients/firebase.js";
import { app } from "../../routes.js";

type Municipalities = {
  items: { code: string; prefecture: string; name: string }[];
};

describe("GET /api/v1/municipalities", () => {
  let user: UserRecord;
  let loginResult: LoginResult;

  beforeAll(async () => {
    user = await auth.createUser({ uid: "test_user_municipalities" });
    loginResult = await login(user);
  });

  afterAll(async () => {
    await auth.deleteUser(user.uid);
  });

  it("グループに入っていなくても、全国の市区町村を返す", async () => {
    const res = await app.request("/api/v1/municipalities", {
      headers: { Authorization: `Bearer ${loginResult.idToken}` },
    });

    expect(res.status).toBe(200);
    const { items } = (await res.json()) as Municipalities;
    expect(new Set(items.map((item) => item.prefecture)).size).toBe(47);
    expect(items).toContainEqual({
      code: "131121",
      prefecture: "東京都",
      name: "世田谷区",
    });
    expect(items).toContainEqual({
      code: "342084",
      prefecture: "広島県",
      name: "府中市",
    });
  });

  it("同じ都道府県に同じ名前の市区町村があれば、郡名で見分けられる", async () => {
    const res = await app.request("/api/v1/municipalities", {
      headers: { Authorization: `Bearer ${loginResult.idToken}` },
    });

    const { items } = (await res.json()) as Municipalities;
    const names = items
      .filter((item) => item.prefecture === "北海道")
      .map((item) => item.name);
    expect(names).toContain("古宇郡泊村");
    expect(names).toContain("国後郡泊村");
    expect(names).not.toContain("泊村");
  });

  it("座標は返さない", async () => {
    const res = await app.request("/api/v1/municipalities", {
      headers: { Authorization: `Bearer ${loginResult.idToken}` },
    });

    const { items } = (await res.json()) as Municipalities;
    expect(items[0]).not.toHaveProperty("latitude");
    expect(items[0]).not.toHaveProperty("longitude");
  });

  it("ログインしていなければ 401", async () => {
    const res = await app.request("/api/v1/municipalities");

    expect(res.status).toBe(401);
  });
});
