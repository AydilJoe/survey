"""Builds assets/weather/cities.txt, the list Kira's weather picks from.

Data: GeoNames (https://www.geonames.org), CC BY 4.0, as packed in the
geonamescache Python package's data folder:
    python3 -I tool/kira/gen_cities.py <folder with cities15000.json>
Every city of 50,000 people or more, and from 15,000 in Malaysia and its
neighbours. The app searches it on the phone, so no search leaves it.
"""
import json, os, re, sys

src = sys.argv[1]
here = os.path.dirname(os.path.abspath(__file__))
cities = json.load(open(os.path.join(src, "cities15000.json"), encoding="utf-8")).values()
countries = json.load(open(os.path.join(src, "countries.json"), encoding="utf-8"))
near = {"MY", "SG", "BN", "ID"}
also = {("MY", "Malacca"): "Melaka", ("MY", "George Town"): "Penang Pulau Pinang", ("MY", "Tanjung Tokong"): "Penang"}
han = re.compile(r"^[\u4e00-\u9fff]{2,6}$")
rows, seen = [], set()
for c in sorted(cities, key=lambda c: -c["population"]):
    cc = c["countrycode"]
    if c["population"] < (15000 if cc in near else 50000):
        continue
    name = c["name"] + (f", {c['admin1code']}" if cc == "US" else "")
    if (cc, name) in seen:
        continue
    seen.add((cc, name))
    zh = next((a for a in c["alternatenames"] if han.match(a)), "")
    words = " ".join(x for x in (also.get((cc, name), ""), zh) if x)
    rows.append(f"{name}\t{cc}\t{c['latitude']:.2f}\t{c['longitude']:.2f}\t{words}".rstrip())
used = {r.split("\t")[1] for r in rows}
head = "\t".join(f"{k}={countries[k]['name']}" for k in sorted(used) if k in countries)
out = os.path.join(here, "../../assets/weather/cities.txt")
open(out, "w", encoding="utf-8").write(head + "\n" + "\n".join(rows) + "\n")
print(len(rows), "cities", os.path.getsize(out) // 1024, "KB")
