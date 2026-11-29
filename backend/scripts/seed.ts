// エミュレータと Staging に、同じ架空のデータを入れる。何度流しても同じ状態になる。
//
// エミュレータ: エミュレータを起動したまま、backend で
//   GCLOUD_PROJECT=demo-nocsis FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099 \
//     FIRESTORE_EMULATOR_HOST=127.0.0.1:8888 pnpm exec tsx scripts/seed.ts
// Staging: Actions の「Seed Staging」から流す。
//
// 入れるのはコードで決まる架空のデータだけ。外から来る中身 (Staging のカレンダー ID と、
// 本物のアカウントの所属) は set_calendars.ts と grant.ts を手元から流して入れる。
// seed はそれらに触らないので、流し直しても残る。
import assert from "node:assert";

import { initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";

const STAGING_PROJECT_ID = "nocsis-development";

const env = process.env;
const projectId = env.GOOGLE_CLOUD_PROJECT || env.GCLOUD_PROJECT;
const emulated = Boolean(
  env.FIRESTORE_EMULATOR_HOST || env.FIREBASE_AUTH_EMULATOR_HOST,
);

if (emulated) {
  // 片方だけだと、もう片方は本物のプロジェクトに書き込む。
  assert(
    env.FIRESTORE_EMULATOR_HOST && env.FIREBASE_AUTH_EMULATOR_HOST,
    "FIRESTORE_EMULATOR_HOST と FIREBASE_AUTH_EMULATOR_HOST は両方設定する",
  );
  assert(
    projectId?.startsWith("demo-"),
    "エミュレータには demo- で始まるプロジェクト ID を使う",
  );
} else {
  // 本番の ID を名指しで弾くのではなく、Staging だけを通す。打ち間違えた別のプロジェクトにも書かない。
  assert(
    projectId === STAGING_PROJECT_ID,
    `エミュレータ以外では ${STAGING_PROJECT_ID} にだけ流せる`,
  );
}

const config = emulated
  ? {
      // e2e/fake_external_apis.ts がこの ID ごとに偽の予定を返す。
      calendars: { classes: "classes", events: "events" },
      slackEventChannelId: "slack",
      // frontend/integration_test/app_test.dart がこのパスワードでログインする。
      memberPassword: "e2e-password",
    }
  : {
      // Staging の ID は外から来る値なので、手元から set_calendars.ts で入れる。seed は今ある値を残す。
      calendars: undefined,
      slackEventChannelId: "",
      // パスワードがあると、誰でもテスト用のアカウントでログインして、グループの中を見られる。
      memberPassword: undefined,
    };

const app = initializeApp({ projectId });
const auth = getAuth(app);
const firestore = getFirestore(app);

// src の Firestore クライアントは既定のアプリを使い回す。上で作ったアプリを使わせるため、作った後に読む。
const { COLLECTION: BINDINGS, grant } = await import("../src/authz/binding.js");
const { subject, user } = await import("../src/authz/principal.js");
const { group, serialize } = await import("../src/authz/resource.js");

// 所属ありのユーザーで、編集を含むすべての画面を確かめられるようにする。
const MEMBER_ROLE = "roles/group.admin";

const GROUP_ID = "test_group";

const testUsers = [
  {
    uid: "test-member",
    email: "member@example.com",
    displayName: "テスト 所属あり",
    password: config.memberPassword,
    joined: true,
  },
  {
    uid: "test-nonmember",
    email: "nonmember@example.com",
    displayName: "テスト 所属なし",
    password: undefined,
    joined: false,
  },
];

const errorCode = (error: unknown) =>
  typeof error === "object" && error !== null && "code" in error
    ? String(error.code)
    : undefined;

const upsertUser = async ({
  uid,
  email,
  displayName,
  password,
}: (typeof testUsers)[number]) => {
  const props = { email, displayName, ...(password ? { password } : {}) };
  try {
    await auth.updateUser(uid, props);
  } catch (error) {
    if (errorCode(error) !== "auth/user-not-found") throw error;
    await auth.createUser({ uid, ...props });
  }
};

const setMembership = async (uid: string, joined: boolean) => {
  if (!joined) {
    // 未参加の画面を確かめるので、ロールを問わずこのグループへの付与を全部外す
    const bindings = await firestore
      .collection(BINDINGS)
      .where("subject", "==", subject(user(uid)))
      .where("resource", "==", serialize(group(GROUP_ID)))
      .get();
    await Promise.all(bindings.docs.map((doc) => doc.ref.delete()));
    return;
  }
  await grant({
    principal: user(uid),
    role: MEMBER_ROLE,
    resource: group(GROUP_ID),
  });
};

const groupRef = firestore.collection("groups").doc(GROUP_ID);
// 読んでから書くまでの間に set_calendars.ts が書いた値を消さないよう、トランザクションにする。
const calendars = await firestore.runTransaction(async (tx) => {
  const existing = (await tx.get(groupRef)).data();
  const calendars = config.calendars ?? {
    classes: String(existing?.classes_calendar_id ?? ""),
    events: String(existing?.events_calendar_id ?? ""),
  };
  tx.set(groupRef, {
    name: "テストグループ",
    classes_calendar_id: calendars.classes,
    events_calendar_id: calendars.events,
    dayduty_start_date: "2000-01-01",
    slack_event_channel_id: config.slackEventChannelId,
    // Slack のトークンが無いので、毎朝の日直通知が落ちる。
    dayduty_notification_enabled: false,
    weather_point: { lat: 35.6812, lon: 139.7671 },
  });
  return calendars;
});

// 1人にしている。日直は日付で回るので、増やすと e2e が表示を確かめる生徒が日によって変わる。
const classmates = [{ stuNo: 1, name: "テスト 太郎" }];
const classmateIds = classmates.map(({ stuNo }) => `${GROUP_ID}_${stuNo}`);
const staleClassmates = await firestore
  .collection("classmates")
  .where("group_id", "==", GROUP_ID)
  .get();
await Promise.all(
  staleClassmates.docs
    .filter((doc) => !classmateIds.includes(doc.id))
    .map((doc) => doc.ref.delete()),
);
await Promise.all(
  classmates.map(({ stuNo, name }) =>
    firestore
      .collection("classmates")
      .doc(`${GROUP_ID}_${stuNo}`)
      .set({
        group_id: GROUP_ID,
        role: "student",
        stuNo,
        name,
        email: `student${stuNo}@example.com`,
        slackUserId: "",
      }),
  ),
);

for (const user of testUsers) {
  await upsertUser(user);
  await setMembership(user.uid, user.joined);
}

// ID は外から来る値なので出さない。無いことだけを知らせる。
if (!calendars.classes || !calendars.events) {
  console.warn(
    "カレンダー ID がまだ無いので、時間割と行事の画面はエラーになる。手元から set_calendars.ts で入れる。",
  );
}

console.log(
  [
    `groups: 1`,
    `classmates: ${classmates.length}`,
    `test users: ${testUsers.length}`,
  ].join("\n"),
);

// 閉じないと gRPC の接続が残り、プロセスが終わらない。
await firestore.terminate();
