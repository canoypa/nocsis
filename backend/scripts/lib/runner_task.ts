import type { Firestore } from "firebase-admin/firestore";

/**
 * 一度だけ流す処理。scripts/runner/<名前>.ts から `run` の名前で export する。
 * apply が false なら、対象を console に出すだけで書かない。返すのは件数
 */
export type RunnerTask = (ctx: {
  firestore: Firestore;
  apply: boolean;
}) => Promise<Record<string, number>>;
