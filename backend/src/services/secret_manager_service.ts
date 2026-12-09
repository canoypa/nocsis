import assert from "node:assert";

import { secretManagerClient } from "../clients/secret_manager.js";

const secretCache = new Map<string, string>();
const versionCache = new Map<string, SecretVersion>();

// 動いているプロジェクトの Secret を読む。Staging から本番の Secret を読ませない。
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
  /** 版の番号。"latest" を読んだときも、そのとき最新だった番号になる */
  version: string;
  value: Buffer;
};

/**
 * Secret の版を、番号と一緒に読む。番号を指した版は中身が変わらないのでキャッシュする
 *
 * @param secretName シークレット名
 * @param version 版の番号か "latest"
 */
export const fetchSecretVersion = async (
  secretName: string,
  version: string,
): Promise<SecretVersion> => {
  const cacheKey = `${secretName}@${version}`;
  const cached = versionCache.get(cacheKey);
  if (cached) return cached;

  const [response] = await secretManagerClient.accessSecretVersion({
    name: secretManagerClient.secretVersionPath(
      currentProjectId(),
      secretName,
      version,
    ),
  });

  const value = response.payload?.data;
  assert(value?.length, "シークレット値を取得できませんでした");
  assert(response.name, "シークレットの版を取得できませんでした");
  const fetched = {
    version: secretManagerClient.matchSecretVersionFromSecretVersionName(
      response.name,
    ) as string,
    value: Buffer.from(value),
  };

  if (version !== "latest") versionCache.set(cacheKey, fetched);

  return fetched;
};

/**
 * キャッシュをクリアする
 * テストでしか使ってない
 *
 * @returns void
 */
export const clearSecretCache = (): void => {
  secretCache.clear();
  versionCache.clear();
};
