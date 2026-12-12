"""Record real archive answers once, for the offline tests (tests/test_archives.py)."""
import json, urllib.parse
from pathlib import Path
import httpx
out = Path("tests/fixtures/archives"); out.mkdir(parents=True, exist_ok=True)
c = httpx.Client(timeout=60, follow_redirects=True)
def mast(req):
    r = c.post("https://mast.stsci.edu/api/v0/invoke", data={"request": json.dumps(req)}); r.raise_for_status(); return r.text
(out/"tic_1504460.json").write_text(mast({"service":"Mast.Catalogs.Filtered.Tic","format":"json","params":{"columns":"ID,ra,dec,Tmag,GAIA,TWOMASS","filters":[{"paramName":"ID","values":["1504460"]}]}}))
caom = mast({"service":"Mast.Caom.Filtered","format":"json","params":{"columns":"obsid,obs_collection,provenance_name,sequence_number,t_exptime,obs_id","filters":[{"paramName":"target_name","values":["1504460"]},{"paramName":"dataproduct_type","values":["timeseries"]}]}})
(out/"caom_1504460.json").write_text(caom)
rows = json.loads(caom)["data"]
keep = [r for r in rows if (r["obs_collection"], r["provenance_name"]) in {("TESS","SPOC"),("HLSP","QLP")}]
prods = json.loads(mast({"service":"Mast.Caom.Products","format":"json","params":{"obsid":",".join(str(r["obsid"]) for r in keep)}}))
prods["data"] = [p for p in prods["data"] if p.get("productFilename","").endswith(("_lc.fits","_llc.fits"))]
(out/"products_1504460.json").write_text(json.dumps(prods))
(out/"tesscut_1504460.json").write_text(c.get("https://mast.stsci.edu/tesscut/api/v0.1/sector", params={"ra":131.965775173441,"dec":-23.9895276581871,"radius":"0m"}).text)
(out/"sesame_wise0855.xml").write_text(c.get("https://cds.unistra.fr/cgi-bin/nph-sesame/-ox/SNV?"+urllib.parse.quote("WISE J085510.83-071442.5")).text)
ibe = c.get("https://irsa.ipac.caltech.edu/ibe/search/wise/neowiser/p1bm_frm", params={"POS":"133.81890825,-7.247048"}).text
lines = ibe.splitlines(); head = [l for l in lines if l.startswith("\\") or l.startswith("|")]; data = [l for l in lines if not (l.startswith("\\") or l.startswith("|"))]
# The recorded sample keeps only the first 80 rows.
head = [f"\\RowsRetrieved = {len(data[:80])}" if l.startswith("\\RowsRetrieved") else l for l in head]
(out/"ibe_wise0855.tbl").write_text("\n".join(head + data[:80]) + "\n")
print({f.name: f.stat().st_size for f in out.iterdir()})

