#!/usr/bin/env bash
# plan ファイルから「どのリソースをどう変えるか」だけを Markdown で出す。
# 属性の値は出さない (公開リポジトリのログに残るため)。変える属性の名前は出す。
set -euo pipefail

PLAN=${1:?plan ファイルを渡す}
TITLE=${2:-plan}

echo "### $TITLE"
echo
terraform show -json "$PLAN" | jq -r '
  [.resource_changes[]?
    | select(.change.actions != ["no-op"] or .change.importing != null)
    | {address, actions: ((if .change.importing != null then ["import"] else [] end)
        + (.change.actions | map(select(. != "no-op")))),
      # 変える属性の名前だけを出す。import した設定をコードに合わせるときに、どこが違うかを見るため。
      attrs: (if .change.actions == ["update"] then
        (.change.before // {}) as $b | (.change.after // {}) as $a
        | (.change.after_unknown // {}) as $u
        | [($a + $u) | keys[] | select($a[.] != $b[.] or ($u[.] // false | [.. | select(. == true)] | length > 0))]
        else [] end)}] as $changes
  | if ($changes | length) == 0 then "変更なし"
    else ($changes[] | "- `\(.actions | join("/"))` \(.address)"
      + (if (.attrs | length) > 0 then " (\(.attrs | join(", ")))" else "" end))
    end'
# check ブロックが通らなかったものを出す。plan の本文は捨てているので、ここでしか見えない。
terraform show -json "$PLAN" | jq -r '
  [.checks[]? | select(.status != "pass")
    | "- check `\(.address.to_display)`: \(.status)"
      + ([.instances[]?.problems[]?.message] | if length > 0 then " (\(join("; ")))" else "" end)]
  | if length > 0 then "", .[] else empty end'
echo
# 一時的: environment の取り込み前の値を見る (公開してよい値だけ)。合わせ終えたら消す。
terraform show -json "$PLAN" | jq -c '.resource_changes[]? | select(.type == "github_repository_environment")
  | {address, before: (.change.before | {prevent_self_review, reviewers, can_admins_bypass, wait_timer, deployment_branch_policy})}'
