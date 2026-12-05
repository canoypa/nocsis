import {
  type Migration,
  updateDocuments,
} from "../services/migration_service.js";

/**
 * 名前の無い先生の行に「先生 n」と入れる。先生の名前を必ず持つ形にするため。
 * n はグループの中で、先生の行をドキュメント ID の順に数えた番号。名前のある先生も数えるので、
 * 流し直しても同じ行に同じ番号が当たる
 */
export const migrate: Migration = async (ctx) => {
  const counters = new Map<string, number>();
  return updateDocuments(
    ctx,
    ctx.firestore.collection("classmates").where("role", "==", "teacher"),
    (doc) => {
      const groupId = doc.get("group_id") as string;
      const n = (counters.get(groupId) ?? 0) + 1;
      counters.set(groupId, n);
      return doc.get("name") === undefined ? { name: `先生 ${n}` } : undefined;
    },
  );
};
