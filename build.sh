#!/bin/bash
# Builds OSRM route files for Sri Lanka into out/. Needs about 1.4 GB of memory.
set -euo pipefail
: "${MAP_URL:?}" "${OSRM_WHEEL:?}" "${OSRM_SHA256:?}"
rm -rf work out; mkdir -p work out; cd work

echo "== OSRM"
curl -fsSL --retry 3 -o osrm.whl "$OSRM_WHEEL"
echo "$OSRM_SHA256  osrm.whl" | sha256sum -c
unzip -q osrm.whl 'osrm/bin/*' 'osrm/share/profiles/*'; chmod +x osrm/bin/*
# Sri Lanka drives on the left
sed -i 's/^\( *\)continue_straight_at_waypoint .*/&\n\1left_hand_driving = true,/' osrm/share/profiles/car.lua
grep -q '^ *left_hand_driving = true,' osrm/share/profiles/car.lua

echo "== Map"
ok=
for try in 1 2 3; do
  want=$(curl -fsSL --retry 3 "$MAP_URL.md5" | cut -c1-32)
  curl -fsSL --retry 3 -o map.osm.pbf "$MAP_URL"
  [ "$(md5sum map.osm.pbf | cut -c1-32)" = "$want" ] && ok=1 && break
  echo "The md5 does not match (try $try)"; sleep 120
done
[ -n "$ok" ] || { echo "The map download could not be verified"; exit 1; }

echo "== Route files"
osrm/bin/osrm-extract -d osmosis --driving-side-index off -p osrm/share/profiles/car.lua map.osm.pbf
osrm/bin/osrm-partition map.osrm
osrm/bin/osrm-customize map.osrm
date=$(grep -aoE '[0-9]{4}-[0-9]{2}-[0-9]{2}' map.osrm.timestamp | head -1)
[ -n "$date" ]

echo "== Test"
osrm/bin/osrm-routed -i 127.0.0.1 -p 5000 -a MLD --mmap=1 map.osrm > routed.log 2>&1 & server=$!
trap 'kill $server 2>/dev/null || true' EXIT
for _ in $(seq 50); do curl -s -o /dev/null http://127.0.0.1:5000/ && break; sleep 0.2; done
python3 ../test-routes.py http://127.0.0.1:5000

echo "== Pack"
name="sri-lanka-$date"; mkdir "$name"
for e in datasource_names ebg_nodes edges fileIndex geometry icd maneuver_overrides names nbg_nodes \
         properties ramIndex timestamp tld tls turn_duration_penalties turn_weight_penalties \
         cells cell_metrics mldgr partition; do ln "map.osrm.$e" "$name/"; done
tar --sort=name --owner=0 --group=0 --numeric-owner --mode=a+rX,u+w,a-x+X --mtime="$date 00:00Z" -cf - "$name" | xz -T0 -6 > ../out/sri-lanka.tar.xz
cd ../out; sha256sum sri-lanka.tar.xz > sri-lanka.tar.xz.sha256; echo "$date" > date
cat > notes.md <<N
OSRM 26.10.0 route files for Sri Lanka (car, MLD), from the OpenStreetMap extract of $date by [Geofabrik](https://download.geofabrik.de/asia/sri-lanka.html).

Map data © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright), under the [Open Database License (ODbL) 1.0](https://opendatacommons.org/licenses/odbl/1-0/).
N
ls -l; cat sri-lanka.tar.xz.sha256
