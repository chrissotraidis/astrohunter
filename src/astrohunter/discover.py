"""Where does it make sense to look? Open catalogs of places, surveys and known sites."""

from __future__ import annotations

import csv
import gzip
import io
import json
import logging
import math
import re
import time
from concurrent.futures import ThreadPoolExecutor

import httpx

from . import sources

NOMINATIM = "https://nominatim.openstreetmap.org/search"
WIKIDATA = "https://query.wikidata.org/sparql"
# Surveys that are offered for download but did not build into usable terrain when tested on 2026-11-12.
PROBLEMS = {
    "ot:NM16_Dorshow": "fetch_terrain fails on it: its tile index has no readable map projection.",
    "ot:NM10_Dorshow": "almost none of its points are classed as ground (0.01 per square metre where tested), so the bare ground cannot be built.",
}
ARCHAEOLOGY = re.compile(
    r"archaeolog|\bmaya\b|prehispanic|pre-?columbian|\bruins\b|cultural heritage|ancient (agricultur|settlement|cit)|"
    r"\bpueblo\b|chaco canyon|hillfort|earthworks", re.IGNORECASE)

logging.getLogger("httpx").setLevel(logging.WARNING)

# Surveys whose points were fetched and built into terrain on 2026-11-12, each with a small box that has ground data.
# The app only offers a survey as a starting point when it is listed here.
CHECKED = {
    "ot:MX13E_Britton": [-88.6448, 21.2883, -88.6410, 21.2920],
    "ot:MX13W_Britton": [-90.1304, 20.4739, -90.1265, 20.4774],
    "ot:MX19_Inomata": [-91.3593, 17.6485, -91.3555, 17.6521],
    "ot:AZ08_Kruse": [-112.0176, 34.2496, -112.0133, 34.2532],
}
_client = httpx.Client(timeout=40, follow_redirects=True,
                       headers={"User-Agent": "astrohunter/0.1 (https://github.com/chrissotraidis/astrohunter)"})


def find_place(query: str, limit: int = 5) -> list[dict]:
    """Look a place name up in OpenStreetMap's gazetteer."""
    r = _client.get(NOMINATIM, params={"q": query, "format": "jsonv2", "limit": limit})
    r.raise_for_status()
    out = []
    for hit in r.json():
        south, north, west, east = (float(v) for v in hit["boundingbox"])
        out.append({"name": hit["display_name"], "kind": hit.get("type"), "lat": float(hit["lat"]), "lon": float(hit["lon"]),
                    "west": west, "south": south, "east": east, "north": north})
    return out


def _catalog() -> list[dict]:
    """Every point-cloud dataset OpenTopography hosts, cached for a week."""
    cache = sources.cache_dir() / "opentopography-catalog.json"
    if not cache.exists() or time.time() - cache.stat().st_mtime > 7 * 86400:
        r = _client.get(sources.OT_CATALOG, timeout=90, params={
            "productFormat": "PointCloud", "minx": -180, "miny": -85, "maxx": 180, "maxy": 85,
            "detail": "true", "outputFormat": "json", "include_federated": "false"})
        r.raise_for_status()
        cache.write_bytes(r.content)
    return [item["Dataset"] for item in json.loads(cache.read_text(encoding="utf-8"))["Datasets"]]


def _bounds(geojson) -> list[float] | None:
    xs, ys = [], []

    def walk(node):
        if isinstance(node, dict):
            for value in node.values():
                walk(value)
        elif isinstance(node, list):
            if len(node) >= 2 and all(isinstance(v, (int, float)) for v in node[:2]):
                xs.append(node[0])
                ys.append(node[1])
            else:
                for value in node:
                    walk(value)

    walk(geojson)
    return [min(xs), min(ys), max(xs), max(ys)] if xs else None


def _fetchable(short_name: str | None) -> bool:
    if not short_name:
        return False
    try:
        return _client.head(f"{sources.OT_BULK}/{short_name}/{short_name}_TileIndex.zip", timeout=15).status_code == 200
    except httpx.HTTPError:
        return False


def open_surveys(keyword: str = "") -> list[dict]:
    """Open lidar surveys on OpenTopography that were flown with archaeology in mind, or that match a keyword."""
    pattern = re.compile(re.escape(keyword), re.IGNORECASE) if keyword else ARCHAEOLOGY
    found, seen = [], set()
    for d in _catalog():
        about = re.sub(r"\s+", " ", re.sub(r"<[^>]+>", " ", d.get("description") or ""))
        text = f"{d.get('name', '')}. {d.get('keywords') or ''}. {about}"
        match = pattern.search(text)
        if not match or d["name"] in seen:
            continue
        seen.add(d["name"])
        box = _bounds((d.get("spatialCoverage") or {}).get("geo"))
        if not box:
            continue
        start = max(match.start() - 90, 0)
        found.append({
            "id": f"ot:{d['alternateName']}" if d.get("alternateName") else None,
            "title": d["name"], "collected": (d.get("temporalCoverage") or "")[:4], "landing_page": d.get("url"),
            "why": text[start:match.end() + 140].strip(),
            "west": box[0], "south": box[1], "east": box[2], "north": box[3],
        })
    with ThreadPoolExecutor(8) as pool:
        ready = list(pool.map(lambda s: _fetchable((s["id"] or "")[3:] or None), found))
    for survey, ok in zip(found, ready):
        survey["fetchable_without_account"] = ok
        survey["checked_start"] = CHECKED.get(survey["id"]) if ok else None
        if survey["id"] in PROBLEMS:
            survey["known_problem"] = PROBLEMS[survey["id"]]
    return sorted(found, key=lambda s: (s["checked_start"] is None, not s["fetchable_without_account"], s["title"]))

# ------------------------------------------------------------ what is already recorded

OVERPASS_HOSTS = (("https://overpass-api.de/api/interpreter", 35), ("https://overpass.private.coffee/api/interpreter", 20))
NRHP = "https://mapservices.nps.gov/arcgis/rest/services/cultural_resources/nrhp_locations/MapServer/0/query"
OPENCONTEXT = "https://opencontext.org/query/.json"


def _wikidata_sites(bbox: list[float]) -> list[dict]:
    w, s, e, n = bbox
    query = f"""SELECT DISTINCT ?item ?itemLabel ?kindLabel ?loc WHERE {{
  SERVICE wikibase:box {{ ?item wdt:P625 ?loc .
    bd:serviceParam wikibase:cornerSouthWest "Point({w} {s})"^^geo:wktLiteral .
    bd:serviceParam wikibase:cornerNorthEast "Point({e} {n})"^^geo:wktLiteral . }}
  ?item wdt:P31 ?kind . ?kind wdt:P279* wd:Q839954 .
  SERVICE wikibase:label {{ bd:serviceParam wikibase:language "en". }} }} LIMIT 2000"""
    r = _client.get(WIKIDATA, params={"query": query}, headers={"Accept": "application/sparql-results+json"})
    r.raise_for_status()
    sites: dict[str, dict] = {}
    for row in r.json()["results"]["bindings"]:
        lon, lat = (float(v) for v in re.findall(r"-?\d+\.?\d*", row["loc"]["value"])[:2])
        sites.setdefault(row["item"]["value"], {"name": row["itemLabel"]["value"], "kind": row["kindLabel"]["value"],
                                                "lon": lon, "lat": lat, "source": "Wikidata", "record": row["item"]["value"]})
    return list(sites.values())


QLEVER_OSM = "https://qlever.dev/api/osm-planet"
QLEVER_QUERY = """PREFIX osmkey: <https://www.openstreetmap.org/wiki/Key:>
PREFIX geo: <http://www.opengis.net/ont/geosparql#>
PREFIX geof: <http://www.opengis.net/def/function/geosparql/>
SELECT ?osm ?name ?type ?centre WHERE {{ ?osm osmkey:historic "archaeological_site" . ?osm geo:hasGeometry/geo:asWKT ?shape .
BIND(geof:centroid(?shape) AS ?centre) BIND(geof:longitude(?centre) AS ?x) BIND(geof:latitude(?centre) AS ?y)
FILTER(?x >= {w} && ?x <= {e} && ?y >= {s} && ?y <= {n})
OPTIONAL {{ ?osm osmkey:name ?name }} OPTIONAL {{ ?osm osmkey:site_type ?type }} }}"""


def _osm_site(kind: str | None, name: str | None, lon: float, lat: float, record: str) -> dict:
    kind = (kind or "archaeological site").replace("_", " ")
    return {"name": name or f"Unnamed {kind}", "kind": kind, "lon": lon, "lat": lat, "source": "OpenStreetMap", "record": record}


def _tsv_value(cell: str) -> str | None:
    cell = cell.strip()
    if not cell:
        return None
    if cell.startswith("<") and cell.endswith(">"):
        return cell[1:-1]
    if cell.startswith('"'):
        cell = cell[1:cell.rindex('"')] if cell.count('"') > 1 else cell[1:]
    return cell.replace("\\t", "\t").replace("\\n", " ").replace('\\"', '"').replace("\\\\", "\\")


def _osm_qlever(bbox: list[float]) -> list[dict]:
    """OpenStreetMap's archaeological sites from QLever, a public query service that holds the whole map."""
    w, s, e, n = bbox
    r = _client.post(QLEVER_OSM, data={"query": QLEVER_QUERY.format(w=w, s=s, e=e, n=n)},
                     headers={"Accept": "text/tab-separated-values"}, timeout=40)
    r.raise_for_status()
    out = []
    for line in r.text.splitlines()[1:]:
        osm, name, kind, centre = (_tsv_value(c) for c in (line.split("\t") + ["", "", "", ""])[:4])
        point = re.findall(r"-?\d+\.?\d*", centre or "")
        if osm and len(point) >= 2:
            out.append(_osm_site(kind, name, float(point[0]), float(point[1]), osm))
    return out


def _osm_overpass(bbox: list[float]) -> list[dict]:
    w, s, e, n = bbox
    query = f"[out:json][timeout:25];nwr[historic=archaeological_site]({s},{w},{n},{e});out center tags 3000;"
    r, failure = None, "no answer"
    for host, patience in OVERPASS_HOSTS:  # the public map services are often busy, so try each in turn
        try:
            r = _client.post(host, data={"data": query}, timeout=patience)
        except httpx.HTTPError as exc:
            failure = str(exc)[:80]
            continue
        if r.status_code == 200:
            break
        failure = f"status {r.status_code}"
    if r is None or r.status_code != 200:
        raise RuntimeError(f"Overpass did not answer ({failure})")
    out = []
    for el in r.json().get("elements", []):
        at = el if "lat" in el else el.get("center")
        if at:
            tags = el.get("tags", {})
            out.append(_osm_site(tags.get("site_type") or tags.get("archaeological_site"), tags.get("name"),
                                 at["lon"], at["lat"], f"https://www.openstreetmap.org/{el['type']}/{el['id']}"))
    return out


def _osm_sites(bbox: list[float]) -> list[dict]:
    """OpenStreetMap's archaeological sites in a box: QLever first, then Overpass, and a week-old answer as a last resort."""
    folder = sources.cache_dir() / "osm-sites"
    folder.mkdir(parents=True, exist_ok=True)
    cache = folder / ("_".join(f"{v:.4f}" for v in bbox) + ".json")
    if cache.exists() and time.time() - cache.stat().st_mtime < 7 * 86400:
        return json.loads(cache.read_text(encoding="utf-8"))
    failures = []
    for reader in (_osm_qlever, _osm_overpass):
        try:
            found = reader(bbox)
        except Exception as exc:  # each service is tried in turn
            failures.append(f"{reader.__name__[5:]}: {str(exc)[:80]}")
            continue
        cache.write_text(json.dumps(found), encoding="utf-8", newline="\n")
        return found
    if cache.exists():
        return json.loads(cache.read_text(encoding="utf-8"))
    raise RuntimeError("the open map services did not answer (" + "; ".join(failures) + ")")


def _nrhp_sites(bbox: list[float]) -> list[dict]:
    w, s, e, n = bbox
    if not (-180 <= w <= -64 and 17 <= n <= 72):  # the register covers the United States only
        return []
    r = _client.get(NRHP, params={
        "where": "ResType='site'", "geometry": f"{w},{s},{e},{n}", "geometryType": "esriGeometryEnvelope", "inSR": 4326,
        "spatialRel": "esriSpatialRelIntersects", "outFields": "RESNAME,NRIS_Refnum", "returnGeometry": "true",
        "outSR": 4326, "resultRecordCount": 2000, "f": "json"})
    r.raise_for_status()
    return [{"name": f["attributes"]["RESNAME"], "kind": "site on the National Register", "lon": f["geometry"]["x"],
             "lat": f["geometry"]["y"], "source": "National Register of Historic Places",
             "record": f"NRIS {f['attributes'].get('NRIS_Refnum')}"}
            for f in r.json().get("features", []) if f.get("geometry")]


DK_REGISTER = "https://www.kulturarv.dk/ffgeoserver/public/wfs"
NAVARRE_REGISTER = "https://idena.navarra.es/ogc/wfs"


def _wfs_points(url: str, layer: str, bbox: list[float], kinds: tuple = ("Point",)) -> list[dict]:
    w, s, e, n = bbox
    r = _client.get(url, params={"service": "WFS", "version": "2.0.0", "request": "GetFeature", "typeNames": layer,
                                 "outputFormat": "application/json", "srsName": "EPSG:4326", "count": 2000,
                                 "bbox": f"{s},{w},{n},{e},urn:ogc:def:crs:EPSG::4326"})
    r.raise_for_status()
    return [f for f in r.json().get("features", []) if f.get("geometry") and f["geometry"]["type"] in kinds]


def _outer_ring(geometry: dict) -> list[list[float]]:
    """The outer ring of a polygon or of a multipolygon's first part, as [lon, lat] pairs; empty for anything else."""
    if geometry.get("type") == "Polygon":
        return [c[:2] for c in geometry["coordinates"][0]]
    if geometry.get("type") == "MultiPolygon":
        return [c[:2] for c in geometry["coordinates"][0][0]]
    return []


def _area_site(ring: list[list[float]], **site) -> dict:
    """A recorded area as a site: its middle as the place, and its outline, so a find inside it counts as on it."""
    return {**site, "lon": sum(c[0] for c in ring) / len(ring), "lat": sum(c[1] for c in ring) / len(ring), "ring": ring}


def _danish_sites(bbox: list[float]) -> list[dict]:
    """Denmark's national register of sites and finds, Fund og Fortidsminder: protected and unprotected sites, as
    points, and the areas it maps."""
    w, s, e, n = bbox
    if e < 8.0 or w > 15.3 or n < 54.5 or s > 57.8:
        return []
    out = []
    def name(p):
        return " ".join(x for x in (p.get("anlaegstype"), f"({p['datering']})" if p.get("datering") else "") if x) or "Recorded site"
    for layer, kind in (("public:fundogfortidsminder_punkt_fredet", "protected"), ("public:fundogfortidsminder_punkt_ikkefredet", "not protected")):
        for f in _wfs_points(DK_REGISTER, layer, bbox):
            p = f["properties"]
            lon, lat = f["geometry"]["coordinates"][:2]
            out.append({"name": name(p), "kind": f"site in Denmark's register, {kind}", "lon": lon, "lat": lat, "source": "Fund og Fortidsminder",
                        "record": p.get("url") or f"Fund og Fortidsminder {p.get('systemnr')}"})
    for f in _wfs_points(DK_REGISTER, "public:fundogfortidsminder_areal_alle", bbox, kinds=("Polygon", "MultiPolygon")):
        ring, p = _outer_ring(f["geometry"]), f["properties"]
        if ring:
            out.append(_area_site(ring, name=name(p), kind="area in Denmark's register", source="Fund og Fortidsminder",
                                  record=p.get("url") or f"Fund og Fortidsminder {p.get('systemnr')}"))
    return out


NO_REGISTER = "https://wfs.geonorge.no/skwms1/wfs.kulturminner"
GML = "{http://www.opengis.net/gml/3.2}"


def _norwegian_sites(bbox: list[float]) -> list[dict]:
    """Norway's heritage register (Riksantikvaren's Askeladden, published openly through Geonorge): localities and the
    single monuments in them. The public copy leaves out records kept back as sensitive."""
    w, s, e, n = bbox
    if e < 4.0 or w > 31.5 or n < 57.8 or s > 71.3:
        return []
    try:
        return _norwegian_wfs(bbox)
    except httpx.HTTPError:
        return _norwegian_api(bbox)   # the map service is sometimes down; Riksantikvaren's own service, by municipality


def _norwegian_api(bbox: list[float]) -> list[dict]:
    """The same register from Riksantikvaren's own service, which filters by municipality, not by box: the
    municipalities at the box's corners and middle are read and the records kept that fall inside it."""
    w, s, e, n = bbox
    towns = set()
    for lon, lat in ((w, s), (w, n), (e, s), (e, n), ((w + e) / 2, (s + n) / 2)):
        r = _client.get("https://nominatim.openstreetmap.org/reverse", params={"lat": lat, "lon": lon, "format": "json", "zoom": 10})
        if r.status_code == 200:
            a = r.json().get("address", {})
            town = a.get("municipality") or a.get("city") or a.get("town")
            if town:
                towns.add(town.replace(" kommune", ""))
    out = []
    for town in towns:
        offset = 0
        while offset < 20_000:
            r = _client.get("https://api.ra.no/kulturminner/collections/kulturminner/items", timeout=120,
                            params={"f": "json", "kommune": town, "limit": 500, "offset": offset})
            r.raise_for_status()
            page = r.json().get("features", [])
            for f in page:
                g, p = f.get("geometry") or {}, f.get("properties") or {}
                ring = _outer_ring(g)
                pts = ring or ([g["coordinates"][:2]] if g.get("type") == "Point" else [])
                if not pts:
                    continue
                lon, lat = sum(c[0] for c in pts) / len(pts), sum(c[1] for c in pts) / len(pts)
                if not (w <= lon <= e and s <= lat <= n):
                    continue
                art = p.get("enkeltminneart") or p.get("lokalitetsart") or "site"
                site = {"name": p.get("navn") or art, "kind": f"{art.lower()} in Norway's heritage register", "source": "Norway's heritage register",
                        "record": p.get("linkKulturminnesøk") or p.get("linkAskeladden") or ""}
                out.append(_area_site(ring, **site) if ring else {**site, "lon": lon, "lat": lat})
            if len(page) < 500:
                break
            offset += 500
    return out


def _norwegian_wfs(bbox: list[float]) -> list[dict]:
    import xml.etree.ElementTree as ET
    w, s, e, n = bbox
    out = []
    for layer, field in (("app:Lokalitet", "lokalitetsart"), ("app:Enkeltminne", "enkeltminneart")):
        r = _client.get(NO_REGISTER, timeout=60, params={"service": "WFS", "version": "2.0.0", "request": "GetFeature", "typeNames": layer,
                                                          "count": 2000, "bbox": f"{s},{w},{n},{e},urn:ogc:def:crs:EPSG::4258"})
        r.raise_for_status()
        for member in ET.fromstring(r.content):
            for feat in member:
                text = {el.tag.split("}")[-1]: (el.text or "").strip() for el in feat.iter() if el.text and el.text.strip()}
                nums = []
                for el in feat.iter():
                    if el.tag in (GML + "pos", GML + "posList") and el.text:
                        v = [float(x) for x in el.text.split()]
                        nums += [[v[i + 1], v[i]] for i in range(0, len(v) - 1, 2)]   # the service gives latitude first
                    if nums and el.tag == GML + "posList":
                        break
                if not nums:
                    continue
                site = {"name": text.get("navn") or text.get(field) or "Recorded site",
                        "kind": f"{(text.get(field) or 'site').lower()} in Norway's heritage register", "source": "Norway's heritage register",
                        "record": text.get("linkAskeladden") or f"Askeladden {text.get('kulturminneId', '')}".strip()}
                out.append(_area_site(nums, **site) if len(nums) > 2 else {**site, "lon": nums[0][0], "lat": nums[0][1]})
    return out


NHLE_SCHEDULED = ("https://services-eu1.arcgis.com/ZOdPfBS3aqqDYPUQ/ArcGIS/rest/services/"
                  "National_Heritage_List_for_England_NHLE_v02_VIEW/FeatureServer/6/query")


def _english_sites(bbox: list[float]) -> list[dict]:
    """England's scheduled monuments, from Historic England's National Heritage List (Open Government Licence). It holds
    designated monuments only; most known sites are in the county records, which are not open."""
    w, s, e, n = bbox
    if e < -6.5 or w > 1.9 or n < 49.8 or s > 55.9:
        return []
    r = _client.get(NHLE_SCHEDULED, params={"where": "1=1", "geometry": f"{w},{s},{e},{n}", "geometryType": "esriGeometryEnvelope",
                                            "inSR": 4326, "spatialRel": "esriSpatialRelIntersects", "outFields": "ListEntry,Name,hyperlink",
                                            "returnGeometry": "true", "outSR": 4326, "f": "geojson", "resultRecordCount": 2000})
    r.raise_for_status()
    out = []
    for f in r.json().get("features", []):
        ring, p = _outer_ring(f.get("geometry") or {}), f.get("properties") or {}
        if ring:
            out.append(_area_site(ring, name=p.get("Name") or "Scheduled monument", kind="scheduled monument in England's National Heritage List",
                                  source="National Heritage List for England",
                                  record=p.get("hyperlink") or f"National Heritage List entry {p.get('ListEntry')}"))
    return out


def _navarre_sites(bbox: list[float]) -> list[dict]:
    """Navarre's register of protected archaeological sites (Bien de Interés Cultural), through IDENA."""
    w, s, e, n = bbox
    if e < -2.6 or w > -0.7 or n < 41.9 or s > 43.35:
        return []
    return [{"name": f["properties"].get("BIC") or "Protected site", "kind": f"{(f['properties'].get('TIPO') or 'site').lower()} in Navarre's register",
             "lon": f["geometry"]["coordinates"][0], "lat": f["geometry"]["coordinates"][1], "source": "Navarre's heritage register",
             "record": f"BIC {f['properties'].get('CBIC')}"}
            for f in _wfs_points(NAVARRE_REGISTER, "IDENA:PATRIM_Sym_BICarqueo", bbox)]


PLEIADES = "https://atlantides.org/downloads/pleiades/dumps/pleiades-places-latest.csv.gz"
PLEIADES_REACH = (-20.0, 10.0, 80.0, 60.0)  # the Greek and Roman world and its neighbours, roughly


def _pleiades_rows() -> list[dict]:
    """Every located place in the Pleiades gazetteer of the ancient world, downloaded once and kept for a month."""
    cache = sources.cache_dir() / "pleiades-places.csv.gz"
    if not cache.exists() or time.time() - cache.stat().st_mtime > 30 * 86400:
        r = _client.get(PLEIADES, timeout=240)
        r.raise_for_status()
        cache.write_bytes(r.content)
    rows = csv.DictReader(io.StringIO(gzip.decompress(cache.read_bytes()).decode("utf-8")))
    return [row for row in rows if row.get("reprLat") and row.get("reprLong")]


def _pleiades_sites(bbox: list[float]) -> list[dict]:
    w, s, e, n = bbox
    rw, rs, re_, rn = PLEIADES_REACH
    if e < rw or w > re_ or n < rs or s > rn:
        return []
    out = []
    for row in _pleiades_rows():
        lon, lat = float(row["reprLong"]), float(row["reprLat"])
        if w <= lon <= e and s <= lat <= n:
            kind = (row.get("featureTypes") or "ancient place").split(",")[0].replace("-", " ")
            out.append({"name": row["title"], "kind": kind, "lon": lon, "lat": lat, "source": "Pleiades",
                        "record": f"https://pleiades.stoa.org{row['path']}" if row.get("path", "").startswith("/") else row.get("path", ""),
                        "periods": row.get("timePeriodsKeys", "")})
    return out


SITE_READERS = {"Wikidata": _wikidata_sites, "OpenStreetMap": _osm_sites, "National Register of Historic Places": _nrhp_sites,
                "Pleiades": _pleiades_sites, "Fund og Fortidsminder": _danish_sites, "Navarre's heritage register": _navarre_sites,
                "Norway's heritage register": _norwegian_sites, "National Heritage List for England": _english_sites}


# The official site registers that are open and mapped, and roughly where each reaches: a find inside one can be checked
# against the record; elsewhere the open lists (OpenStreetMap, Wikidata, Pleiades) hold only part of what is known.
REGISTERS = {
    "Fund og Fortidsminder": ("Denmark", (8.0, 54.5, 15.3, 57.8), "every recorded site, protected or not"),
    "Norway's heritage register": ("Norway", (4.0, 57.8, 31.5, 71.3), "every recorded site, except those kept back as sensitive"),
    "National Heritage List for England": ("England", (-6.5, 49.8, 1.9, 55.9), "scheduled monuments only"),
    "Navarre's heritage register": ("Navarre", (-2.6, 41.9, -0.7, 43.35), "protected sites only"),
}

READER_REACH = {name: box for name, (_, box, _) in REGISTERS.items()} | {"National Register of Historic Places": (-180.0, 17.0, -64.0, 72.0)}


def covering_registers(lon: float, lat: float) -> list[dict]:
    """The open official registers whose country holds a place, with what each lists. Boxes are rough, so a register is
    named only when the place is also inside its country's ground-model outline where one is kept."""
    from . import national
    outlines = {"Denmark": "dk:dhm-terraen", "Norway": "no:nhm-dtm-1m", "England": "uk:ea-dtm-1m", "Navarre": "es:navarra-mdt-2m"}
    out = []
    for name, (country, (w, s, e, n), holds) in REGISTERS.items():
        if not (w <= lon <= e and s <= lat <= n):
            continue
        ring = national.NATIONAL.get(outlines[country], {}).get("outline")
        if ring and not national._inside(lon, lat, ring):
            continue
        out.append({"register": name, "country": country, "holds": holds})
    return out


def shade(bbox: list[float]) -> dict:
    """What a search here can do: "find_and_check" (open lidar and an open site register), "find" (open lidar, the official
    records closed) or "no_lidar". The middle of the box decides."""
    from . import national
    lon, lat = (bbox[0] + bbox[2]) / 2, (bbox[1] + bbox[3]) / 2
    lidar = bool(national.find(bbox))
    if not lidar:
        try:
            lidar = any(not d.get("seafloor") for d in sources.find_data(bbox) if d.get("id"))
        except Exception:  # the catalogues being down is not the same as no lidar; say only what was seen
            lidar = False
    registers = covering_registers(lon, lat)
    full = [r for r in registers if "only" not in r["holds"]]
    if lidar and full:
        return {"shade": "find_and_check", "registers": registers,
                "words": f"Can find and check: open lidar, and {full[0]['register']} lists {full[0]['holds']}."}
    if lidar:
        return {"shade": "find", "registers": registers,
                "words": "Can find, not fully check: open lidar, but the official site records here are not open"
                         + (f" ({registers[0]['register']} lists {registers[0]['holds']})." if registers else ".")}
    return {"shade": "no_lidar", "registers": registers, "words": "No open lidar AstroHunter reads covers this place yet."}


def _reaches(name: str, bbox: list[float]) -> bool:
    return name not in READER_REACH or _overlaps(READER_REACH[name], bbox)


def _answered(silent: list[str], bbox: list[float]) -> list[str]:
    """The site lists asked for this box that answered, so a short list is not mistaken for a source that was down."""
    down = {line.split(":")[0] for line in silent}
    return [name for name in SITE_READERS if name not in down and _reaches(name, bbox)]


def _overlaps(a: tuple, b: list[float]) -> bool:
    return a[0] <= b[2] and b[0] <= a[2] and a[1] <= b[3] and b[1] <= a[3]


def recorded_sites(bbox: list[float]) -> tuple[list[dict], list[str]]:
    """Sites on open record inside a box, from every source that answers, and the sources that did not. A national
    register is asked only where it reaches, so a record never says Denmark's register was read for a find in Arizona."""
    readers = {name: reader for name, reader in SITE_READERS.items() if _reaches(name, bbox)}
    sites, silent, seen = [], [], set()
    with ThreadPoolExecutor(3) as pool:
        jobs = {name: pool.submit(reader, bbox) for name, reader in readers.items()}
    for name, job in jobs.items():
        try:
            found = job.result()
        except Exception as exc:  # one source being down should not hide the others
            silent.append(f"{name}: {str(exc)[:120]}")
            continue
        for site in found:
            key = (re.sub(r"\W+", "", site["name"].lower()), round(site["lon"], 2), round(site["lat"], 2))
            if key not in seen:
                seen.add(key)
                sites.append(site)
    return sites, silent


def known_sites(bbox: list[float]) -> dict:
    """Recorded sites inside a box, listed by name, distance and direction from its centre. No coordinates."""
    w, s, e, n = bbox
    cx, cy = (w + e) / 2, (s + n) / 2
    sites, silent = recorded_sites(bbox)
    listed = []
    for site in sites:
        east_km = (site["lon"] - cx) * 111.32 * math.cos(math.radians(cy))
        north_km = (site["lat"] - cy) * 110.54
        bearing = (math.degrees(math.atan2(east_km, north_km)) + 360) % 360
        listed.append({"name": site["name"], "kind": site["kind"], "source": site["source"],
                       "km_from_centre": round(math.hypot(east_km, north_km), 1),
                       "direction": ["N", "NE", "E", "SE", "S", "SW", "W", "NW"][int((bearing + 22.5) // 45) % 8],
                       "record": site["record"]})
    listed.sort(key=lambda site: site["km_from_centre"])
    by_source: dict[str, int] = {}
    for site in listed:
        by_source[site["source"]] = by_source.get(site["source"], 0) + 1
    out = {"count": len(listed), "by_source": by_source, "sources_that_answered": _answered(silent, bbox), "nearest": listed[:40]}
    if silent:
        out["sources_that_did_not_answer"] = silent
    return out


def survey_area(bbox: list[float]) -> dict:
    """What is openly available and already recorded for an area: lidar coverage and known sites."""
    w, s, e, n = bbox
    if e - w > 2 or n - s > 2:
        raise ValueError("Keep the area under 2 degrees on a side. Use find_place to narrow it down first.")
    out: dict = {"area_km2": round((e - w) * 111.32 * math.cos(math.radians((s + n) / 2)) * (n - s) * 110.54)}
    lidar = sources.find_data(bbox)
    out["open_lidar"] = [{k: d.get(k) for k in ("id", "source", "title", "collected")} for d in lidar if d.get("id")]
    out["known_sites"] = known_sites(bbox)
    out["how_to_read"] = RECORD_CAVEAT
    return out


RECORD_CAVEAT = ("Open lidar with few recorded sites is where a search adds most. The site lists come from Wikidata, "
                 "OpenStreetMap and the public part of the US National Register. All three are far from complete: in the "
                 "United States the full site files are held by each State Historic Preservation Office and are not "
                 "public, and other countries keep theirs with a heritage authority. A short list does not mean nothing "
                 "is known there. records_in_open_context counts published records in the region, which in the United States "
                 "includes state site-file entries placed only at county level: it shows how much is known that the named "
                 "lists miss. Only the literature and the authority can settle what is known at one spot.")


def find_gaps(bbox: list[float], cells: int = 4) -> dict:
    """Split a region into a grid and rank the cells: open lidar first, then the fewest sites on open record."""
    w, s, e, n = bbox
    if e - w > 2 or n - s > 2:
        raise ValueError("Keep the region under 2 degrees on a side. Use find_place to narrow it down first.")
    sites, silent = recorded_sites(bbox)
    usgs = [f for f in sources._usgs_index() if sources._overlaps(f["geometry"], bbox)]
    surveys = []
    for d in _catalog():
        box = _bounds((d.get("spatialCoverage") or {}).get("geo"))
        if box and not (box[2] < w or box[0] > e or box[3] < s or box[1] > n) and d.get("alternateName"):
            text = f"{d.get('name', '')}. {d.get('keywords') or ''}. {d.get('description') or ''}"
            surveys.append((f"ot:{d['alternateName']}", box, bool(ARCHAEOLOGY.search(text))))
    dx, dy = (e - w) / cells, (n - s) / cells
    # National ground models on land, matched by their rough outlines (the seafloor and token-only services are left out).
    from . import national
    lands = [(key, d["outline"]) for key, d in national.NATIONAL.items()
             if not d.get("seafloor") and not d.get("token") and d.get("outline") and national._overlaps(bbox, d["outline"])]
    grid = []
    for row in range(cells):
        for col in range(cells):
            cw, cs = w + col * dx, n - (row + 1) * dy
            cell = [cw, cs, cw + dx, cs + dy]
            lidar = [f"usgs:{f['properties']['name']}" for f in usgs if sources._overlaps(f["geometry"], cell)]
            flown = [sid for sid, box, arch in surveys
                     if arch and not (box[2] < cell[0] or box[0] > cell[2] or box[3] < cell[1] or box[1] > cell[3])]
            lidar += [sid for sid, box, _ in surveys
                      if not (box[2] < cell[0] or box[0] > cell[2] or box[3] < cell[1] or box[1] > cell[3])]
            lidar += [f"national:{key}" for key, ring in lands if national._overlaps(cell, ring)]
            inside = [x for x in sites if cell[0] <= x["lon"] < cell[2] and cell[1] <= x["lat"] < cell[3]]
            by_source: dict[str, int] = {}
            for x in inside:
                by_source[x["source"]] = by_source.get(x["source"], 0) + 1
            grid.append({
                "cell": f"{'ABCDEFGH'[row]}{col + 1}", "west": round(cell[0], 4), "south": round(cell[1], 4),
                "east": round(cell[2], 4), "north": round(cell[3], 4),
                "area_km2": round(dx * 111.32 * math.cos(math.radians(cs + dy / 2)) * dy * 110.54),
                "open_lidar_datasets": len(lidar), "open_lidar": lidar[:4], "flown_for_archaeology": flown,
                "recorded_sites": len(inside), "by_source": by_source, "examples": [x["name"] for x in inside[:4]]})
    totals: dict[str, int] = {}
    for x in sites:
        totals[x["source"]] = totals.get(x["source"], 0) + 1
    covered = [c for c in grid if c["open_lidar_datasets"]]
    covered.sort(key=lambda c: (not c["flown_for_archaeology"], c["recorded_sites"]))
    from .answers import calibration_site
    for c in covered[:8]:
        first = (c["open_lidar"] or [""])[0]
        c["calibration"] = {k: v for k, v in calibration_site([c["west"], c["south"], c["east"], c["north"]], first).items() if k != "how"}
    try:
        published = search_records("", bbox, 1)["total"]
    except Exception:
        published = None
    out = {"grid": f"{cells} by {cells}, rows A (north) to {'ABCDEFGH'[cells - 1]} (south), columns 1 (west) to {cells} (east)",
           "sites_on_open_record": len(sites), "by_source": totals, "sources_that_answered": _answered(silent, bbox),
           "records_in_open_context": published, "cells_with_open_lidar": len(covered),
           "cells_without_open_lidar": len(grid) - len(covered), "ranked": covered[:8],
           # Every cell, small enough for a map layer: counts only, never a site's name or place.
           "cells": [{k: c[k] for k in ("cell", "west", "south", "east", "north", "recorded_sites", "open_lidar_datasets")}
                     | {"flown_for_archaeology": bool(c["flown_for_archaeology"])} for c in grid],
           "ranking_basis": "Survey coverage and public record density. Assess archaeological research priority separately against published work.",
           "how_to_read": RECORD_CAVEAT}
    if silent:
        out["sources_that_did_not_answer"] = silent
    return out


def search_records(query: str, bbox: list[float] | None = None, limit: int = 10) -> dict:
    """Search Open Context, an open archive of published excavation and survey data."""
    params = {"rows": min(limit, 50), "response": "metadata,uri-meta"}
    if query:
        params["q"] = query
    if bbox:
        params["bbox"] = ",".join(str(v) for v in bbox)
    r = _client.get(OPENCONTEXT, params=params, timeout=60)
    r.raise_for_status()
    data = r.json()
    rows = data.get("oc-api:has-results") or (data if isinstance(data, list) else [])
    return {"total": data.get("totalResults") if isinstance(data, dict) else len(rows), "records": [{
        "label": x.get("label"), "kind": x.get("item category"), "project": x.get("project label"),
        "where": x.get("context label"), "from_year": x.get("early bce/ce"), "to_year": x.get("late bce/ce"),
        "link": x.get("href")} for x in rows[:limit]]}


def open_resources(topic: str = "") -> list[dict]:
    """The open archives a search can draw on: what each holds, how big it is, and whether these tools read it."""
    try:
        surveys = len(_catalog())
    except Exception:
        surveys = None
    try:
        usgs = len(sources._usgs_index())
    except Exception:
        usgs = None
    rows = [
        {"name": "USGS 3DEP", "kind": "lidar", "region": "United States",
         "holds": "Public-domain lidar point clouds covering most of the United States.",
         "size": f"{usgs} collections in the public index" if usgs else "size not read", "read_by": "find_data, fetch_terrain, find_gaps",
         "note": "Flown for mapping, not archaeology, so most of it has never been searched for earthworks."},
        {"name": "OpenTopography", "kind": "lidar", "region": "World, mostly the Americas",
         "holds": "Research lidar surveys, including ones flown for archaeologists.",
         "size": f"{surveys} point-cloud datasets in its catalog" if surveys else "size not read", "read_by": "open_surveys, find_data, fetch_terrain",
         "note": "Only datasets published as bulk files can be fetched without an account. open_surveys says which."},
        {"name": "OpenStreetMap", "kind": "recorded sites", "region": "World",
         "holds": "Places mapped by volunteers, including archaeological sites.",
         "size": "231,107 features tagged as archaeological sites (taginfo, 12 November 2026)", "read_by": "survey_area, find_gaps, check_modern",
         "note": "Coverage is uneven: dense in parts of Europe, thin elsewhere. Sites are read through QLever, a public query service that holds the whole map, with Overpass as the fallback."},
        {"name": "National Register of Historic Places", "kind": "recorded sites", "region": "United States",
         "holds": "The public, non-restricted listings of the US National Park Service.",
         "size": "74,636 point listings and 22,905 mapped boundaries (queried 12 November 2026)", "read_by": "survey_area, find_gaps",
         "note": "Archaeological sites with restricted locations are left out of the public layer on purpose."},
        {"name": "Wikidata", "kind": "recorded sites", "region": "World",
         "holds": "The open database behind Wikipedia, with archaeological sites that have an entry.",
         "size": "not counted", "read_by": "survey_area, find_gaps", "note": "Holds well-known sites; thin for ordinary ones."},
        {"name": "Open Context", "kind": "published records", "region": "World",
         "holds": "Published excavation and survey data: finds, features, site files, images. It also hosts the Digital "
                  "Index of North American Archaeology.",
         "size": "2,439,980 records (queried 12 November 2026)", "read_by": "search_records",
         "note": "Records are what projects chose to publish, so a place with none may still be well studied."},
        {"name": "OpenAlex", "kind": "literature", "region": "World", "holds": "An open index of scholarly books and papers.",
         "size": "not counted", "read_by": "search_literature, read_source",
         "note": "Finds titles and abstracts. Many publishers refuse to show the full text to a program."},
        {"name": "Environment Agency lidar composite DTM", "kind": "lidar", "region": "England",
         "holds": "A 1 m bare-ground model of England built from the agency's lidar, under the Open Government Licence.",
         "size": "a grid of 576,000 by 661,000 one-metre cells (read from the service's coverage description, 12 November 2026)",
         "read_by": "find_data, fetch_terrain (id uk:ea-dtm-1m)",
         "note": "A ready-made ground model, not raw points, so a section shows the profile only. The service is slow: allow a few minutes per square km."},
        {"name": "AHN, Actueel Hoogtebestand Nederland", "kind": "lidar", "region": "Netherlands",
         "holds": "The national 0.5 m bare-ground model of the Netherlands, CC0.",
         "size": "a grid of 540,000 by 625,000 half-metre cells (read from the service's coverage description, 12 November 2026)",
         "read_by": "find_data, fetch_terrain (id nl:ahn-dtm-05m)", "note": "A ready-made ground model, not raw points."},
        {"name": "IGN LiDAR HD", "kind": "lidar", "region": "France",
         "holds": "The ground model (MNT) from France's national lidar programme, at 0.5 m, under the Etalab open licence.",
         "size": "a layer spanning metropolitan France and Corsica (extent read from the service, 12 November 2026); parts may not be published yet",
         "read_by": "find_data, fetch_terrain (id fr:lidarhd-mnt)", "note": "A ready-made ground model, not raw points. A box with no data comes back as outside the survey."},
        {"name": "Digitaal Hoogtemodel Vlaanderen II", "kind": "lidar", "region": "Flanders, Belgium",
         "holds": "A 1 m bare-ground model of Flanders, open data of the Flemish government.",
         "size": "a grid of 247,000 by 102,000 one-metre cells (read from the service's coverage description, 14 November 2026)",
         "read_by": "find_data, fetch_terrain (id be:dhmv-dtm-1m)", "note": "A ready-made ground model, not raw points."},
        {"name": "Nasjonal høydemodell", "kind": "lidar", "region": "Norway",
         "holds": "The national 1 m bare-ground model of Norway, from Kartverket, CC BY 4.0.",
         "size": "a grid of about 1,250,000 by 1,600,000 one-metre cells (read from the service's coverage description, 14 November 2026); the far north and the mountains have gaps",
         "read_by": "find_data, fetch_terrain (id no:nhm-dtm-1m)", "note": "A ready-made ground model, not raw points. The service takes about 15 seconds for a quarter of a square km."},
        {"name": "Estonian elevation model", "kind": "lidar", "region": "Estonia",
         "holds": "The national 1 m bare-ground model of Estonia, open data of the Land and Spatial Development Board.",
         "size": "a grid of 375,000 by 260,000 one-metre cells (read from the service's coverage description, 14 November 2026)",
         "read_by": "find_data, fetch_terrain (id ee:dtm-1m)", "note": "A ready-made ground model, not raw points. The service is slow: about 12 seconds for a sixth of a square km."},
        {"name": "swissALTI3D", "kind": "lidar", "region": "Switzerland",
         "holds": "The national 0.5 m bare-ground model of Switzerland, open government data from swisstopo.",
         "size": "one file for each square km (read from swisstopo's file catalog, 14 November 2026)",
         "read_by": "find_data, fetch_terrain (id ch:swissalti3d-05m)", "note": "A ready-made ground model, not raw points. Only the needed part of each file is read."},
        {"name": "ČÚZK DMR 5G", "kind": "lidar", "region": "Czechia",
         "holds": "The national 2 m bare-ground model of Czechia, from lidar flown 2009 to 2013, open data of ČÚZK (CC BY 4.0).",
         "size": "a 2 m grid of the whole country (read from the image service's description, 17 November 2026)",
         "read_by": "find_data, fetch_terrain (id cz:dmr5g)", "note": "A ready-made ground model, not raw points. About 4 seconds for a quarter of a square km."},
        {"name": "HRDEM, Natural Resources Canada", "kind": "lidar", "region": "Canada, mostly the south",
         "holds": "A mosaic of 1 m terrain models, mostly from lidar, under the Open Government Licence – Canada.",
         "size": "a 1 m grid wherever Canada and its provinces have flown lidar (read from the service's coverage description, 17 November 2026)",
         "read_by": "find_data, fetch_terrain (id ca:hrdem)", "note": "A ready-made ground model, not raw points. About 14 seconds for half a square km."},
        {"name": "VIRTUAL SHIZUOKA", "kind": "lidar", "region": "Shizuoka Prefecture, Japan",
         "holds": "A 0.5 m bare-ground model from lidar flown 2019 to 2025, open data of Shizuoka Prefecture (CC BY 4.0).",
         "size": "one zipped grid for each 300 by 400 m map sheet (read from the public file store, 19 November 2026)",
         "read_by": "find_data, fetch_terrain (id jp-22:shizuoka-dem)", "note": "A ready-made ground model, not raw points. About 4 seconds for a third of a square km."},
        {"name": "INFOMAR", "kind": "sonar", "region": "Irish waters",
         "holds": "Multibeam sonar surveys of the seabed around Ireland, as one depth model (CC BY 4.0).",
         "size": "a grid of about 4 m on the ground (read from the image service's description, 17 November 2026)",
         "read_by": "find_data, fetch_terrain (id ie:infomar)", "note": "Large wrecks show at this size; small ones may not. Charts of cables are not read for Irish waters."},
        {"name": "Pleiades", "kind": "recorded sites", "region": "Ancient Mediterranean and Near East",
         "holds": "A gazetteer of ancient places: settlements, forts, sanctuaries, roads, with their periods.",
         "size": "42,534 places, 34,931 of them with a location (read from the open download, 12 November 2026)",
         "read_by": "survey_area, find_gaps", "note": "Downloaded once (about 7 MB) and kept for a month. Strong for the Greek and Roman world, thin outside it."},
        {"name": "tDAR, the Digital Archaeological Record", "kind": "published records", "region": "Mostly the Americas",
         "holds": "Reports, datasets and images deposited by archaeologists.", "size": "several hundred thousand resources by its own account",
         "read_by": "read_source, one page at a time", "note": "Its search interface for programs needs approval from its staff."},
        {"name": "State and national site files", "kind": "recorded sites", "region": "Each state or country",
         "holds": "The full official record of known sites, held by a State Historic Preservation Office or a national heritage authority.",
         "size": "not public", "read_by": "none",
         "note": "This is why nothing found here is called new. A find that matches no open source is reported to the authority, which checks its own files."},
        {"name": "Not yet checked by AstroHunter", "kind": "other", "region": "Various",
         "holds": "The Archaeology Data Service (UK), EAMENA (Middle East and North Africa), declassified CORONA satellite "
                  "imagery and historic aerial photographs (these need an account at USGS EarthExplorer), and other national lidar "
                  "(Denmark needs an account; Slovenia, Spain, Scotland and others were not checked).",
         "size": "not checked", "read_by": "none", "note": "Named so you know they exist. These tools do not read them and their sizes were not verified."},
    ]
    if topic:
        rows = [x for x in rows if topic.lower() in json.dumps(x).lower()]
    return rows
