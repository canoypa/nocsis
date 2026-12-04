import { getApps, initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";

export const firebaseApp = getApps().at(0) ?? initializeApp();
export const auth = getAuth(firebaseApp);
export const firestore = getFirestore(firebaseApp);

/** Firestore の接続は最初の読み込みで始まるので、要求が来る前に1回読んでおく */
export const connectFirestoreAhead = async (): Promise<void> => {
  try {
    await firestore.listCollections();
  } catch (err) {
    console.warn(
      JSON.stringify({
        severity: "WARNING",
        message: `Firestore の接続を先に始められませんでした: ${err}`,
      }),
    );
  }
};
