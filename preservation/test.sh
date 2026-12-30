set -euo pipefail
umask 077
work="$RUNNER_TEMP/pair"
cp -r "$work/backend/qa" "$work/ui/qa-pres"
cp preservation/*.mjs "$work/ui/qa-pres/"
cd "$work/ui/qa-pres"
export QA_URL=http://127.0.0.1:8082 PLAYWRIGHT_EXECUTABLE_PATH=/usr/bin/google-chrome
export QA_SESSION_FILE="$work/session.json" QA_FIXTURES_FILE="$work/previews.json" QA_FOLDER_FIXTURES="$work/folders.json" QA_OUTPUT_DIR="$work/out"
mkdir "$QA_OUTPUT_DIR"
sed -i 's/192\.168\.1\.119/127.0.0.1/g' dev-*.php client-{folder-pointer,library,library-preview}-browser.mjs
python3 - <<'PY'
p='client-folder-pointer-browser.mjs'
s=open(p).read()
i=s.index("        'ssh',")
j=s.index('        {',i)
s=s[:i]+"""        'docker',
        ['exec','-i','-u','www-data','app','php','/dev/stdin','inspect',fixtures.run],
"""+s[j:]
open(p,'w').write(s)
PY
docker network create --internal --subnet 172.28.0.0/24 fixture
secret=$(openssl rand -hex 24)
key=base64:$(openssl rand -base64 32)
echo "::add-mask::$secret"
echo "::add-mask::$key"
docker run -d --network fixture --name mysql -e MYSQL_DATABASE=ninja -e MYSQL_USER=ninja -e MYSQL_PASSWORD="$secret" -e MYSQL_ROOT_PASSWORD="$secret" mysql:8.0
docker run -d --network fixture --name redis redis:7-alpine
fb=filebrowser/filebrowser@sha256:6b3e3b44e6c77f8a673d04a21de5afdadf159c9e24e1517641bc9d34bddd2b62
docker run -d --name file-library --network fixture --user 0 --entrypoint /bin/sh -e FIXTURE="$secret" "$fb" -ec '
mkdir -p /srv
/bin/filebrowser -d /fixture.db config init --root /srv --address 0.0.0.0 --port 80 >/dev/null
/bin/filebrowser -d /fixture.db users add reviewer "$FIXTURE" --perm.admin >/dev/null
exec /bin/filebrowser -d /fixture.db -r /srv -a 0.0.0.0 -p 80'
for i in {1..60}; do docker exec mysql sh -c 'MYSQL_PWD="$MYSQL_PASSWORD" mysql -h127.0.0.1 -uninja ninja -e "SELECT 1"' 2>/dev/null && break; sleep 2; done
docker run -d --network fixture --ip 172.28.0.7 --name app -e APP_ENV=production -e REQUIRE_HTTPS=false -e SESSION_SECURE_COOKIE=false -e APP_URL="$QA_URL" -e APP_KEY="$key" \
 -e DB_CONNECTION=mysql -e DB_HOST=mysql -e DB_DATABASE=ninja -e DB_DATABASE3=ninja -e DB_USERNAME=ninja -e DB_PASSWORD="$secret" \
 -e MULTI_DB_ENABLED=false -e NINJA_ENVIRONMENT=selfhost -e CACHE_DRIVER=redis -e CACHE_STORE=redis -e REDIS_HOST=redis -e SESSION_DRIVER=redis -e QUEUE_CONNECTION=sync -e MAIL_MAILER=array -e SCOUT_DRIVER=null -e BROADCAST_DRIVER=log \
 -e IN_USER_EMAIL=fixture@example.test -e IN_PASSWORD="$secret" -e INTEGRATECORE_FILES_ENABLED=true -e INTEGRATECORE_FILES_URL=http://file-library -e INTEGRATECORE_FILES_USERNAME=reviewer -e INTEGRATECORE_FILES_PASSWORD="$secret" ic-fixture
source "$work/backend/scripts/integratecore-release/common.sh"
wait_health app || { docker logs app 2>&1|grep -E 'Exception|Error|failed|SQLSTATE'|cut -c1-100|tail -8; exit 1; }
migrations_ready app
docker exec app php artisan integratecore:consulting-hours-mobile 1
docker exec -i -u www-data app php < "$GITHUB_WORKSPACE/preservation/seed.php" > "$work/seed.json"
docker exec -i -u www-data app php /dev/stdin create <dev-session.php >"$QA_SESSION_FILE"
run=$(openssl rand -hex 8)
docker exec -i -u www-data app php /dev/stdin create "$run" <dev-preview-fixtures.php >"$QA_FIXTURES_FILE"
docker exec -i -u www-data app php /dev/stdin create "$run" <dev-folder-pointer-fixtures.php >"$QA_FOLDER_FIXTURES"
jq -r '.token,.portal_key' "$QA_SESSION_FILE" |while read -r v; do echo "::add-mask::$v"; done
jq -r '.token.value,.contacts[].portal_key' "$QA_FOLDER_FIXTURES" |while read -r v; do echo "::add-mask::$v"; done
# Loopback only; app and storage have no egress. No artifacts or sessions uploaded.
node -e 'const net=require("net");net.createServer(c=>{const s=net.connect(80,"172.28.0.7");c.on("error",()=>s.destroy());s.on("error",()=>c.destroy());c.pipe(s).pipe(c)}).listen(8082,"127.0.0.1")' &
proxy=$!
trap 'kill "$proxy"' EXIT
sleep 1
curl -fsS "$QA_URL/health" |jq -e '.status=="ok"'
curl -fsS --max-time 5 -o /dev/null -w "React entry %{http_code}\n" "$QA_URL/clients"
failed=0
# Only the disposable DB made in this Actions job. Restore into a separate schema.
test "$QA_URL" = http://127.0.0.1:8082 && test "$GITHUB_ACTIONS" = true
test "$(docker inspect -f '{{.Config.Image}}' app)" = ic-fixture
docker exec mysql sh -ec '
export MYSQL_PWD="$MYSQL_ROOT_PASSWORD"
mysqldump -uroot --single-transaction --quick --no-tablespaces --routines --triggers ninja >/tmp/synthetic.sql
grep -q "^-- Dump completed" /tmp/synthetic.sql
mysql -uroot -e "CREATE DATABASE synthetic_restore"
mysql -uroot synthetic_restore </tmp/synthetic.sql
for tbl in clients documents client_file_folders tasks; do
 a=$(mysql -uroot -Nse "CHECKSUM TABLE ninja.$tbl" |cut -f2)
 b=$(mysql -uroot -Nse "CHECKSUM TABLE synthetic_restore.$tbl" |cut -f2)
 test -n "$a" && test "$a" != NULL && test "$a" = "$b" || exit 1
done'
docker exec app bash -euc '
mkdir /tmp/fixture-restore
tar --acls --xattrs -C /var/www/html -czf /tmp/synthetic.tgz storage/app
tar -C /tmp/fixture-restore -xzf /tmp/synthetic.tgz
diff -qr storage/app /tmp/fixture-restore/storage/app >/dev/null'
echo "PASS generated SQL and storage recovery"
for suite in client-library-browser client-library-preview-browser client-folder-pointer-browser hours templates visibility; do
  echo "Checking $suite"
  node "$suite.mjs" || failed=1
done
exit "$failed"
