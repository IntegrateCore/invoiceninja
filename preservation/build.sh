set -euo pipefail
work="$RUNNER_TEMP/pair"
mkdir "$work"
for r in backend ui; do
  repo=invoiceninja; rev=$BACKEND
  if [[ $r == ui ]]; then repo=invoiceninja-ui; rev=$(cat "$work/backend/scripts/integratecore-release/ui-revision"); fi
  [[ $rev =~ ^[a-f0-9]{40}$ ]]
  git init -q "$work/$r"
  git -C "$work/$r" fetch --depth 1 "https://github.com/IntegrateCore/$repo.git" "$rev"
  git -C "$work/$r" checkout -q FETCH_HEAD
  test "$(git -C "$work/$r" rev-parse HEAD)" = "$rev"
  echo "$repo $rev"
done
cd "$work/backend"
bash scripts/integratecore-release/test-release-gates.sh
sed -n '/^composer install /,/^\[\[ -z .*find public .*tinymce/p' scripts/integratecore-release/candidate.sh > "$work/assets.sh"
grep -q 'Legacy editor in release' "$work/assets.sh"
source "$work/assets.sh"
test -s public/index.html && test -s public/build/manifest.json
docker build --platform linux/amd64 --build-arg "SYSTEM_PACKAGES_WEEK=$(date -u +%G-W%V)" -t ic-fixture .
