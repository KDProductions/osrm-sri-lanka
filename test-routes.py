"""Asks for a few known routes and stops the build if one looks wrong."""
import json, sys, urllib.request

base = sys.argv[1].rstrip("/")
# name, from, to, shortest and longest believable distance in km
ROUTES = [
    ("Colombo to Kandy", (79.8612, 6.9271), (80.6337, 7.2906), 95, 145),
    ("Colombo to Galle", (79.8612, 6.9271), (80.2210, 6.0535), 100, 150),
    ("Colombo to Jaffna", (79.8612, 6.9271), (80.0070, 9.6615), 320, 450),
    ("Kandy to Trincomalee", (80.6337, 7.2906), (81.2335, 8.5874), 150, 230),
    ("Matara to Badulla", (80.5353, 5.9549), (81.0550, 6.9934), 120, 240),
    ("Inside Colombo", (79.8612, 6.9271), (79.8997, 6.8511), 8, 18),
]
bad = 0
for name, a, b, low, high in ROUTES:
    url = f"{base}/route/v1/driving/{a[0]},{a[1]};{b[0]},{b[1]}?overview=full&geometries=geojson"
    try:
        with urllib.request.urlopen(url, timeout=20) as r:
            j = json.load(r)
        km = j["routes"][0]["distance"] / 1000
        ok = j["code"] == "Ok" and low <= km <= high and len(j["routes"][0]["geometry"]["coordinates"]) > 10
        print(f"{'ok ' if ok else 'BAD'} {name}: {km:.1f} km, {j['routes'][0]['duration'] / 60:.0f} min")
    except Exception as e:
        ok = False
        print(f"BAD {name}: {e}")
    bad += not ok
sys.exit(1 if bad else 0)
