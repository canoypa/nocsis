#!/usr/bin/env bash
# 使い方: firebase emulators:exec --only auth,firestore --project demo-nocsis \
#           'bash scripts/smoke_backend.sh'
set -euo pipefail

BACKEND_URL="${BACKEND_URL:-http://127.0.0.1:8080}"
AUTH_URL="http://${FIREBASE_AUTH_EMULATOR_HOST:-127.0.0.1:9099}"
FIRESTORE_URL="http://${FIRESTORE_EMULATOR_HOST:-127.0.0.1:8888}"
PROJECT_ID="${PROJECT_ID:-demo-nocsis}"
ENDPOINT="${BACKEND_URL}/api/v1/me"

fail() {
  echo "::error::$*" >&2
  exit 1
}

echo "backend の起動を待つ: ${BACKEND_URL}"
for _ in $(seq 1 30); do
  code=$(curl -s -o /dev/null -w '%{http_code}' "$ENDPOINT" || true)
  [ "$code" != "000" ] && break
  sleep 1
done
[ "$code" != "000" ] || fail "backend が 30 秒以内に起動しませんでした"

echo "未認証のリクエストが 401 になること"
[ "$code" = "401" ] || fail "未認証で ${code} が返りました (期待値 401)"

echo "Auth エミュレータでユーザーを作る"
signup=$(curl -sf -X POST -H 'Content-Type: application/json' \
  -d '{"returnSecureToken":true}' \
  "${AUTH_URL}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=dummy")
id_token=$(jq -er '.idToken' <<<"$signup")
uid=$(jq -er '.localId' <<<"$signup")

echo "Firestore エミュレータにグループと付与を書き込む"
# 本物の ID トークンを使わないのは、firestore.rules がクライアントを全面拒否するため。
# Bearer owner はエミュレータ専用の管理者扱いでルールを迂回する。
firestore_create() {
  curl -sf -X POST -H 'Authorization: Bearer owner' -H 'Content-Type: application/json' \
    -d "$2" \
    "${FIRESTORE_URL}/v1/projects/${PROJECT_ID}/databases/(default)/documents/$1" >/dev/null
}
firestore_create 'groups?documentId=smoke_group' '{
  "fields": {
    "name": {"stringValue": "Smoke Group"},
    "classes_calendar_id": {"stringValue": "classes"},
    "events_calendar_id": {"stringValue": "events"},
    "dayduty_start_date": {"stringValue": "2000-01-01"},
    "slack_event_channel_id": {"stringValue": "slack"},
    "weather_point": {"mapValue": {"fields": {
      "lat": {"doubleValue": 35.0},
      "lon": {"doubleValue": 135.0}
    }}}
  }
}'
# 参加は role_bindings の付与で表す。doc ID は backend が決めるハッシュだが、読む側は
# subject で引くので、ここでは自動の ID で足りる。
firestore_create 'role_bindings' "{
  \"fields\": {
    \"subject\": {\"stringValue\": \"user:${uid}\"},
    \"role\": {\"stringValue\": \"roles/group.viewer\"},
    \"resource\": {\"stringValue\": \"group:smoke_group\"}
  }
}"

echo "認証付きで所属のグループを取得できること"
body=$(curl -s -w '\n%{http_code}' -H "Authorization: Bearer ${id_token}" "$ENDPOINT")
code=$(tail -n1 <<<"$body")
body=$(sed '$d' <<<"$body")
[ "$code" = "200" ] || fail "認証付きで ${code} が返りました: ${body}"
jq -e '.memberships | length == 1 and .[0].group.id == "smoke_group" and .[0].group.name == "Smoke Group"' \
  <<<"$body" >/dev/null || fail "レスポンスが想定と違います: ${body}"

# 定期ジョブの Cloud Run Job は、同じイメージでエントリポイントだけを替えて動かす。
if [ -n "${JOBS_IMAGE:-}" ]; then
  echo "定期ジョブのエントリポイントが動いて終わること"
  timeout 60 docker run --rm --network host \
    --env GCLOUD_PROJECT="$PROJECT_ID" \
    --env FIREBASE_AUTH_EMULATOR_HOST="${AUTH_URL#http://}" \
    --env FIRESTORE_EMULATOR_HOST="${FIRESTORE_URL#http://}" \
    "$JOBS_IMAGE" node --enable-source-maps dist/jobs.js dayduty-finalize ||
    fail "定期ジョブのエントリポイントが失敗しました"

  # マイグレーションも同じイメージで動く。ビルドで別のファイルにしたものを、イメージの中で見つけられること
  for mode in "" --apply; do
    echo "マイグレーションのエントリポイントが動いて終わること (${mode:-ドライラン})"
    timeout 60 docker run --rm --network host \
      --env GCLOUD_PROJECT="$PROJECT_ID" \
      --env FIRESTORE_EMULATOR_HOST="${FIRESTORE_URL#http://}" \
      "$JOBS_IMAGE" node --enable-source-maps dist/migrate.js ${mode:+"$mode"} ||
      fail "マイグレーションのエントリポイントが失敗しました (${mode:-ドライラン})"
  done
  curl -sf -H 'Authorization: Bearer owner' \
    "${FIRESTORE_URL}/v1/projects/${PROJECT_ID}/databases/(default)/documents/_migrations" |
    jq -e '.documents | length > 0' >/dev/null ||
    fail "--apply で流したマイグレーションが _migrations に記録されていません"
fi

echo "backend のスモークテストに成功しました"
