import assert from "node:assert";

import { secretManagerClient } from "../clients/secret_manager.js";

const secretCache = new Map<string, string>();
// 認証ライブラリの推測 (gcloud の設定やメタデータサーバー) には頼らない。別のプロジェクトを読みうる。
const currentProjectId = () => {
  const projectId =
    process.env.GOOGLE_CLOUD_PROJECT ?? process.env.GCLOUD_PROJECT;
  assert(projectId, "GOOGLE_CLOUD_PROJECT が設定されていません");
  return projectId;
};

/**
 * Secret Manager からシークレットを取得する
 *
 * @param secretName シークレット名
 * @param options.cache false なら、キャッシュを使わずに読む
 * @returns シークレット値
 */
export const fetchSecret = async (
  secretName: string,
  { cache = true }: { cache?: boolean } = {},
): Promise<string> => {
  // キャッシュ済みならキャッシュから取得する
  const cachedValue = cache ? secretCache.get(secretName) : undefined;
  if (cachedValue) return cachedValue;

  const secretPath = secretManagerClient.secretVersionPath(
    currentProjectId(),
    secretName,
    "latest",
  );

  const [version] = await secretManagerClient.accessSecretVersion({
    name: secretPath,
  });

  const secret = version.payload?.data?.toString();
  assert(secret, "シークレット値を取得できませんでした");

  if (cache) secretCache.set(secretName, secret);

  return secret;
};

export type SecretVersion = {
  /** "latest" を読んだときも、そのとき最新だったバージョンになる */
  version: string;
  value: Buffer;
};

/**
 * Secret をバージョンを指して読み、読んだバージョンと一緒に返す
 *
 * @param secretName シークレット名
 * @param version バージョン ("1" などか "latest")
 */
export const fetchSecretVersion = async (
  secretName: string,
  version: string,
): Promise<SecretVersion> => {
  const [response] = await secretManagerClient.accessSecretVersion({
    name: secretManagerClient.secretVersionPath(
      currentProjectId(),
      secretName,
      version,
    ),
  });

  const value = response.payload?.data;
  assert(value?.length, "シークレット値を取得できませんでした");
  const resolved = String(
    secretManagerClient.matchSecretVersionFromSecretVersionName(
      response.name ?? "",
    ) ?? "",
  );
  assert(resolved, "シークレットのバージョンを取得できませんでした");

  return { version: resolved, value: Buffer.from(value) };
};

/**
 * キャッシュをクリアする
 * テストでしか使ってない
 *
 * @returns void
 */
export const clearSecretCache = (): void => {
  secretCache.clear();
};
