# OSRM route files for Sri Lanka

Ready-made [OSRM](https://project-osrm.org) route files for driving in Sri Lanka, built twice a month from the [Geofabrik extract](https://download.geofabrik.de/asia/sri-lanka.html) of OpenStreetMap.

The newest build is always in the [latest release](../../releases/latest): `sri-lanka.tar.xz` and its `sha256`. Unpacked it is about 390 MB.

```bash
curl -LO https://github.com/KDProductions/osrm-sri-lanka/releases/latest/download/sri-lanka.tar.xz
tar -xJf sri-lanka.tar.xz
osrm-routed --algorithm MLD --mmap=1 sri-lanka-*/map.osrm
```

Use OSRM 26.10.0, the version the files are built with. Memory-mapped (`--mmap=1`), the server needs under 300 MB.

## How it is built

`.github/workflows/build-map.yml` runs `build.sh` on the 1st and 15th of each month, or by hand from the Actions tab:

1. Download the extract and check its md5.
2. Build the route files with OSRM's car profile, set to drive on the left.
3. Ask for six known routes. If one looks wrong, nothing is published.
4. Publish the files as a release and keep the newest four, plus `map-2026-12-22`, which `install/osrm.sh` downloads.

## Licence

Map data © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright), available under the [Open Database License (ODbL) 1.0](https://opendatacommons.org/licenses/odbl/1-0/). The route files are a database derived from it and are offered under the same licence. If you show routes from them, credit OpenStreetMap.

OSRM is made by the [Project OSRM contributors](https://github.com/Project-OSRM/osrm-backend) under the BSD 2-Clause licence.
