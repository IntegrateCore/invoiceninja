#!/usr/bin/env bash
# Promote the exact image that passed on-prem when both branches share a commit.
set -euo pipefail
source "$(dirname "$0")/common.sh"
out=$1
[[ $GITHUB_REF_NAME == main ]] || exit 0
runs="repos/$GITHUB_REPOSITORY/actions/runs?branch=dev&event=push&head_sha=$GITHUB_SHA&per_page=100"
run=$(gh api "$runs" --jq '[.workflow_runs[] | select(.path == ".github/workflows/release.yml" and .head_repository.full_name == "IntegrateCore/invoiceninja")] | first | .id // empty')
[[ -n $run ]] || exit 0
echo "Checking dev deployment run $run"
for ((attempt=0; attempt<120; attempt++)); do
    state=$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$run" --jq '.conclusion // .status')
    case "$state" in
        success) break ;;
        queued|in_progress|pending|waiting|requested) sleep 15 ;;
        *) fail "Dev run $run concluded $state for this same revision" ;;
    esac
done
[[ $state == success ]] || fail "Dev deployment is still running"
artifact=$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$run/artifacts" --jq '.artifacts[] | select(.name=="verified-deployment" and (.expired|not)) | .id')
# Once the receipt expires, rebuild the exact sources and run the candidate gates again.
[[ -n $artifact ]] || exit 0
directory=$(mktemp -d)
trap 'rm -rf -- "$directory"' EXIT
gh run download "$run" -R "$GITHUB_REPOSITORY" -n verified-deployment -D "$directory"
read_handoff "$directory/handoff.json"
[[ $backend == "$GITHUB_SHA" && $ui == "$(cat "$(dirname "$0")/ui-revision")" ]] || fail "Staged source mismatch"
cp "$directory/handoff.json" "$out"
echo "Reusing the image verified on dev"
