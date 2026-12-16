#!/usr/bin/env bash
# FYONA Partners — development copy of the users' server (owner 16-12-2026).
#
# A second, separate instance of the QA server on the development machine:
#   users API  https://qa.fyonacompany.com:18843  (Caddy, own process)
#   API        127.0.0.1:18185                    (own PostgreSQL + Redis)
# It never touches the QA service, its database or its files, and nothing
# in production. Removing it: `devenv.sh destroy`.
#
#   devenv.sh init     one time: copy of the QA data (database restored from
#                      a fresh dump, users' push tokens removed, new sign-in
#                      secret, no R2 keys) + the systemd units
#   devenv.sh deploy   put the current branch's backend live (keeps 3 releases)
#   devenv.sh destroy  stop and remove the units and the copy (asks first)
set -euo pipefail
umask 077
cmd="${1:?init | deploy | destroy}"
work="$(cd "$(dirname "$0")/../.." && pwd)"
base=/opt/fyona-partners-dev
state=/var/lib/private/fyona-partners-dev
qa_state=/var/lib/private/fyona-directory-qa-enroll/run
unit=fyona-partners-dev
port_api=18185
port_tls=18843
pg_bin=/usr/lib/postgresql/18/bin
pydir=$(readlink /opt/fyona-directory-qa/releases/"$(systemctl cat fyona-directory-qa-enroll | grep -o 'business-6193-relay\.[0-9a-f]*' | head -1)"/python)

release() {
  local rel="$base/releases/$(git -C "$work" rev-parse --short=8 HEAD)-$(date +%H%M%S)"
  install -d -m 0755 "$base" "$base/releases" "$rel" "$rel/tools" "$rel/backend"
  install -m 0644 "$work/tools/run_directory_pilot_lab.py" "$rel/tools/"
  cp -a "$work/backend/app" "$rel/backend/app"
  find "$rel/backend" -name '__pycache__' -type d -prune -exec rm -r {} +
  find "$rel/backend" -type d -exec chmod 0755 {} +
  find "$rel/backend" -type f -exec chmod 0644 {} +
  ln -s "$pydir" "$rel/python"
  ln -sfn "$rel" "$base/current"
  ls -1dt "$base"/releases/* | tail -n +4 | xargs -r rm -rf
  echo "$rel"
}

units() {
  local cur_rel
  cur_rel=$(systemctl cat fyona-directory-qa-enroll | grep -o '/opt/fyona-directory-qa/releases/business-6193-relay\.[0-9a-f]*' | head -1)
  install -m 0600 "$cur_rel/rollback/ledger-continuity" "$base/ledger-continuity"
  cat > /etc/systemd/system/$unit.service <<EOF
# FYONA Partners development copy of the users' server (owner 16-12-2026).
# Separate from fyona-directory-qa-enroll: own state, database, ports.
[Unit]
Description=FYONA Partners DEV — users' server copy with the marketers system
After=network.target

[Service]
DynamicUser=yes
StateDirectory=fyona-partners-dev
StateDirectoryMode=0700
PrivateTmp=yes
ProtectHome=yes
ProtectSystem=strict
NoNewPrivileges=yes
MemoryMax=1500M
MemorySwapMax=0
CPUQuota=120%
TasksMax=200
TimeoutStopSec=45s
KillMode=mixed
Restart=on-failure
RestartSec=5s
IPAddressDeny=any
IPAddressAllow=127.0.0.0/8 ::1/128
RestrictAddressFamilies=AF_UNIX AF_INET AF_INET6
EnvironmentFile=/root/.config/fyona-erp/admin-panel.env
LoadCredential=ledger-continuity:$base/ledger-continuity
Environment=FYONA_QA_REMOTE=1 FYONA_QA_SIGNUP=1 FYONA_PYTHON=$pydir/python3
Environment=FYONA_QA_ENROLL_NEW_LEDGER=1 FYONA_QA_CASH_RELAY=1 FYONA_QA_EMPLOYEE_FINANCE=1 FYONA_QA_CASH_LINK=1
Environment=FYONA_QA_ENROLL_PORT=$port_api FYONA_PUBLIC_ORIGIN=https://qa.fyonacompany.com:$port_tls
Environment=FYONA_ENVIRONMENT_LABEL=partners-dev FYONA_QA_API_WORKERS=1 FYONA_QA_DB_POOL=6 FYONA_QA_DB_OVERFLOW=4
Environment=FYONA_QA_PG_SHARED_BUFFERS=64MB FYONA_QA_PG_MAX_CONNECTIONS=40 MALLOC_ARENA_MAX=2
ExecStart=/bin/sh -c 'exec /usr/bin/python3 $base/current/tools/run_directory_pilot_lab.py "\$\$STATE_DIRECTORY/run"'

[Install]
WantedBy=multi-user.target
EOF
  sed -e "s#https://qa.fyonacompany.com:18443#https://qa.fyonacompany.com:$port_tls#" \
      -e 's#{\$FYONA_QA_UPSTREAM:127.0.0.1:18084}#127.0.0.1:'"$port_api"'#g' \
      /opt/fyona-directory-qa/tools/Caddyfile > "$base/Caddyfile"
  grep -q ":$port_tls" "$base/Caddyfile"
  ! grep -q '18084\|18443' "$base/Caddyfile"
  chmod 0644 "$base/Caddyfile"
  local tls=/root/.local/share/fyona-erp/qa/phase-one-6193/tls-qa/conf/live/qa.fyonacompany.com
  cat > /etc/systemd/system/$unit-tls.service <<EOF
# FYONA Partners DEV — HTTPS in front of $unit (port $port_tls only).
[Unit]
Description=FYONA Partners DEV HTTPS ($port_tls)
After=$unit.service

[Service]
DynamicUser=yes
StateDirectory=fyona-partners-dev-tls
ProtectHome=yes
ProtectSystem=strict
PrivateTmp=yes
NoNewPrivileges=yes
MemoryMax=120M
CPUQuota=20%
Restart=on-failure
RestartSec=3s
LoadCredential=qa.crt:$tls/fullchain.pem
LoadCredential=qa.key:$tls/privkey.pem
Environment=FYONA_QA_TLS_BIND=148.230.115.21
ExecStart=/bin/sh -c 'export XDG_DATA_HOME="\$\$STATE_DIRECTORY" XDG_CONFIG_HOME="\$\$STATE_DIRECTORY"; export FYONA_QA_CERT="\$\$CREDENTIALS_DIRECTORY/qa.crt" FYONA_QA_KEY="\$\$CREDENTIALS_DIRECTORY/qa.key"; exec /opt/fyona-directory-qa/tools/caddy run --config $base/Caddyfile --adapter caddyfile'

[Install]
WantedBy=multi-user.target
EOF
  systemctl daemon-reload
}

case "$cmd" in
init)
  test ! -e "$state" || { echo "already initialised: $state"; exit 1; }
  release >/dev/null
  install -d -m 0700 "$state" "$state/run"
  # Private files of the QA instance, minus: its database files, logs, mail
  # store, the R2 keys (a copy must never delete the QA instance's objects),
  # the Stripe keys (live keys; Stripe's webhooks reach QA, which shares these
  # organisations — a card payment here could activate one there) and its
  # port list. The sign-in secret stays: the saved settings (test
  # payment keys, SMS providers) are encrypted with a key derived from it.
  tar -C "$qa_state" --exclude=./postgres --exclude='./*.log' --exclude=./mailpit.sqlite \
      --exclude=./cloudflare.env --exclude=./ports.json --exclude="./stripe.env*" \
      --exclude=./uploads --exclude=./write-freeze -cf - . | tar -C "$state/run" -xf -
  python3 - "$state/run/ports.json" <<'PY'
import json, socket, sys
ports = []
while len(ports) < 4:
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0)); p = s.getsockname()[1]
    if p not in ports and p not in (18085, 18185):
        ports.append(p)
open(sys.argv[1], "w").write(json.dumps(ports) + "\n")
PY
  # Database: a fresh dump of the QA database restored into its own cluster.
  qa_pg=$(python3 -c "import json;print(json.load(open('$qa_state/ports.json'))[0])")
  dump=$(mktemp /tmp/opencode/partners-dev-dump.XXXXXX)
  "$pg_bin/pg_dumpall" -h "$qa_state/postgres" -p "$qa_pg" -U postgres > "$dump"
  # Built where the postgres account can reach (the state folder is 0700
  # root), then moved in; systemd gives it to the service's own user.
  work_pg=$(mktemp -d /tmp/opencode/partners-dev-pg.XXXXXX); chmod 0711 "$work_pg"
  install -d -o postgres -g postgres -m 0700 "$work_pg/data" "$work_pg/sock"
  runuser -u postgres -- "$pg_bin/initdb" -D "$work_pg/data" -U postgres \
      --auth-local=trust --auth-host=scram-sha-256 >/dev/null
  runuser -u postgres -- "$pg_bin/pg_ctl" -D "$work_pg/data" -l "$work_pg/sock/pg.log" \
      -o "-c listen_addresses='' -k $work_pg/sock" -w start >/dev/null
  chmod 0644 "$dump"
  runuser -u postgres -- "$pg_bin/psql" -q -h "$work_pg/sock" -U postgres -d postgres -f "$dump" >/dev/null 2>"$work_pg/restore.err" || true
  grep -v 'already exists' "$work_pg/restore.err" | head -5 || true
  # Nobody's phone may get a push from this copy: users' push tokens go.
  runuser -u postgres -- "$pg_bin/psql" -q -h "$work_pg/sock" -U postgres -d directory_pilot -c \
      "DELETE FROM device_tokens; SELECT count(*) AS users FROM users;"
  # The QA server's write-owner record goes: the copy claims its own database
  # (otherwise it holds itself closed as a restored copy — correct elsewhere).
  runuser -u postgres -- "$pg_bin/psql" -q -h "$work_pg/sock" -U postgres -d directory_pilot -c \
      "DELETE FROM app_config WHERE key='write_freeze.owner';"
  runuser -u postgres -- "$pg_bin/pg_ctl" -D "$work_pg/data" -m fast -w stop >/dev/null
  rm -f "$dump"
  install -d -m 0700 "$state/run/postgres"
  mv "$work_pg/data" "$state/run/postgres/data"
  rm -rf "$work_pg"
  touch "$state/run/postgres/db-initialized"
  units
  systemctl enable --now $unit.service
  for _ in $(seq 1 120); do
    curl -q --noproxy '*' -fsS --max-time 3 "http://127.0.0.1:$port_api/api/v1/health/ready" 2>/dev/null | grep -q ready && break
    sleep 1
  done
  systemctl enable --now $unit-tls.service
  echo "ready: https://qa.fyonacompany.com:$port_tls"
  ;;
deploy)
  rel=$(release)
  systemctl restart $unit.service
  for _ in $(seq 1 120); do
    if curl -q --noproxy '*' -fsS --max-time 3 "http://127.0.0.1:$port_api/api/v1/health/ready" 2>/dev/null | grep -q ready; then
      echo "ready: $rel"; exit 0
    fi
    sleep 1
  done
  echo "NOT READY — see journalctl -u $unit"; exit 1
  ;;
destroy)
  read -r -p "Remove the FYONA Partners development copy (units, database copy, files)? [yes/N] " a
  test "$a" = yes
  systemctl disable --now $unit-tls.service $unit.service || true
  rm -f /etc/systemd/system/$unit.service /etc/systemd/system/$unit-tls.service
  systemctl daemon-reload
  rm -rf "$state" /var/lib/private/fyona-partners-dev-tls "$base"
  ;;
*) exit 2 ;;
esac
