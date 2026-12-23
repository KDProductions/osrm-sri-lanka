# OSRM on the live server. It runs only while a route is needed, only for this
# server (127.0.0.1:5000), and it can never take more than the limits below.
# It adds: user osrm, /opt/osrm and four osrm units in /etc/systemd/system.
# It changes nothing in the sites, nginx, PHP, MySQL or the firewall.
# If any step fails, everything it added is removed again.
set -Eeuo pipefail

MAP_URL='https://github.com/KDProductions/osrm-sri-lanka/releases/download/map-2026-12-22/sri-lanka.tar.xz'
MAP_SHA='4f47cb8444a4240176e37182343d7c8ec7064eaea409549fc4827483cd7957a9'
MAP_NAME='sri-lanka-2026-12-22'
OSRM_URL='https://files.pythonhosted.org/packages/02/c2/8aba6802adb86b150b65a339c9ee25ae9cbacf9a472ddac66e49f0948d0e/osrm_bindings-26.10.0-cp312-abi3-manylinux_2_28_x86_64.whl'
OSRM_SHA='840d6f82812eb9f9e17c71eb9083dfa15f3be2bfec4965c32aefa48b00d3a951'
D=/opt/osrm; U=/etc/systemd/system

say()  { echo "== $*"; }
stop() { echo "STOPPED: $*"; exit 1; }
remove_all() {
  systemctl disable --now osrm-update.timer osrm.socket >/dev/null 2>&1 || true
  systemctl stop osrm-update.service osrm.service osrm-routed.service osrm.slice >/dev/null 2>&1 || true
  rm -f $U/osrm.socket $U/osrm.service $U/osrm-routed.service $U/osrm.slice $U/osrm-update.service $U/osrm-update.timer
  systemctl daemon-reload
  systemctl reset-failed osrm.socket osrm.service osrm-routed.service >/dev/null 2>&1 || true
  if id osrm >/dev/null 2>&1; then userdel osrm; fi
  rm -rf /opt/osrm
}

[ "$(id -u)" = 0 ] || stop "run this with sudo"
if [ "${1:-}" = remove ]; then
  remove_all; echo "OSRM is removed."; free -m | head -2; exit 0
fi

say "1. Checks (nothing is changed yet)"
. /etc/os-release
[ "$ID $VERSION_ID $(uname -m)" = "ubuntu 22.04 x86_64" ] || stop "this is not Ubuntu 22.04 on x86_64"
[ "$(stat -fc %T /sys/fs/cgroup)" = cgroup2fs ] || stop "memory limits can't be guaranteed here (no cgroup v2)"
for c in memory cpu; do grep -qw $c /sys/fs/cgroup/cgroup.controllers || stop "limit '$c' is not available"; done
for c in curl python3 tar xz ss; do command -v $c >/dev/null || stop "$c is missing"; done
[ ! -e $D ] && ! id osrm >/dev/null 2>&1 && [ ! -e $U/osrm.socket ] || stop "OSRM is already there; remove it first"
[ -z "$(ss -ltnH '( sport = :5000 or sport = :5001 )')" ] || stop "port 5000 or 5001 is already used"
[ "$(df --output=avail -m /opt | tail -1)" -ge 3000 ] || stop "less than 3 GB of disk is free"
[ "$(awk '/MemAvailable/{print int($2/1024)}' /proc/meminfo)" -ge 700 ] || stop "less than 700 MB of memory is available"
echo "All fine. Memory now:"; free -m | head -2

trap 'c=$?; trap - ERR EXIT; if [ $c != 0 ]; then echo "FAILED, so everything is removed again."; journalctl -u osrm-routed.service -n 5 --no-pager -o cat 2>/dev/null || true; remove_all; fi; exit $c' EXIT
renice -n 19 $$ >/dev/null; ionice -c3 -p $$

say "2. Download the official OSRM 26.10.0 and the Sri Lanka map (checked by hash)"
useradd --system --no-create-home --home-dir $D --shell /usr/sbin/nologin osrm
install -d -m 755 $D $D/bin $D/map
curl -fsSL --retry 3 --limit-rate 10M -o $D/osrm.whl "$OSRM_URL"
echo "$OSRM_SHA  $D/osrm.whl" | sha256sum -c --quiet
(cd $D && python3 -I -c 'import zipfile; open("bin/osrm-routed","wb").write(zipfile.ZipFile("osrm.whl").read("osrm/bin/osrm-routed"))')
chmod 755 $D/bin/osrm-routed; rm $D/osrm.whl
curl -fsSL --retry 3 --limit-rate 10M -o $D/map.tar.xz "$MAP_URL"
echo "$MAP_SHA  $D/map.tar.xz" | sha256sum -c --quiet
tar -C $D/map --no-same-owner --no-same-permissions -xJf $D/map.tar.xz; rm $D/map.tar.xz
chmod -R u=rwX,go=rX $D/map
ln -s "$MAP_NAME" $D/map/current
echo "OK: $(du -sh $D | cut -f1) in $D"

say "3. Services with hard limits"
cat > $U/osrm.slice <<'UNIT'
[Unit]
Description=Hard limits for everything OSRM does on this server
[Slice]
MemoryMax=500M
MemorySwapMax=0
CPUWeight=1
CPUQuota=50%
IOWeight=1
TasksMax=48
UNIT
cat > $U/osrm.socket <<'UNIT'
[Unit]
Description=OSRM entrance, for this server only
[Socket]
ListenStream=127.0.0.1:5000
[Install]
WantedBy=sockets.target
UNIT
hardening='User=osrm
Slice=osrm.slice
Nice=19
IOSchedulingClass=idle
OOMScoreAdjust=1000
LimitCORE=0
NoNewPrivileges=yes
CapabilityBoundingSet=
ProtectSystem=strict
ProtectHome=yes
InaccessiblePaths=-/var/www -/var/lib/mysql -/etc/mysql
PrivateTmp=yes
PrivateDevices=yes
ProtectProc=invisible
ProtectClock=yes
ProtectHostname=yes
ProtectKernelLogs=yes
ProtectKernelModules=yes
ProtectKernelTunables=yes
ProtectControlGroups=yes
RestrictAddressFamilies=AF_INET AF_UNIX
IPAddressDeny=any
IPAddressAllow=localhost
RestrictNamespaces=yes
RestrictRealtime=yes
RestrictSUIDSGID=yes
LockPersonality=yes
MemoryDenyWriteExecute=yes
SystemCallArchitectures=native
SystemCallFilter=@system-service
UMask=0077'
cat > $U/osrm.service <<UNIT
[Unit]
Description=OSRM doorway: first request starts OSRM, 15 quiet minutes stop it
BindsTo=osrm-routed.service
After=osrm-routed.service
[Service]
ExecStart=/lib/systemd/systemd-socket-proxyd --connections-max=64 --exit-idle-time=15min 127.0.0.1:5001
$hardening
UNIT
cat > $U/osrm-routed.service <<UNIT
[Unit]
Description=OSRM route server for Sri Lanka
StopWhenUnneeded=yes
[Service]
ExecStart=$D/bin/osrm-routed --ip 127.0.0.1 --port 5001 --threads 1 --verbosity WARNING --algorithm MLD --mmap=1 --max-viaroute-size 10 --max-table-size 3 --max-trip-size 3 --max-matching-size 3 $D/map/current/map.osrm
ExecStartPost=/bin/bash -c 'while [ -d /proc/\$MAINPID ]; do (exec 3<>/dev/tcp/127.0.0.1/5001) 2>/dev/null && exit 0; sleep 0.1; done; exit 1'
TimeoutStartSec=30
TimeoutStopSec=5
$hardening
UNIT
systemctl daemon-reload
systemctl enable --now osrm.socket 2>/dev/null
echo "OK: waiting on 127.0.0.1:5000, nothing running yet"

say "4. A real route, Colombo to Kandy"
R='http://127.0.0.1:5000/route/v1/driving/79.8612,6.9271;80.6337,7.2906?overview=false&generate_hints=false'
echo "Link: $R"
J=$(curl -fsS -m 20 -w '\n%{time_total}' "$R")
echo "First answer, including the start: ${J##*$'\n'} seconds"
echo "Again: $(curl -fsS -m 20 -o /dev/null -w '%{time_total}' "$R") seconds"
echo "${J%$'\n'*}" | python3 -I -c '
import json, sys
j = json.load(sys.stdin); r = j["routes"][0]
assert j["code"] == "Ok" and 90 < r["distance"] / 1000 < 150, "wrong route"
print(json.dumps(j)); print("Distance %.1f km, about %d minutes" % (r["distance"] / 1000, r["duration"] / 60))'

say "5. Memory"
echo "OSRM now: $(( $(cat /sys/fs/cgroup/osrm.slice/memory.current) / 1048576 )) MB of 500 MB, stops by itself after 15 quiet minutes"
free -m | head -2
say "INSTALLED"
