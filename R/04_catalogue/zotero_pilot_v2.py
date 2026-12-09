"""Put the gold set v2 in its own Zotero collection, "pilot v2" (17 Nov 2026).

The documents are ordinary corpus documents already in the shared library, so
they are ADDED to the collection (an item can sit in several collections) and
never uploaded again. Each item also gets the tag "pilot v2: G2-xx" so the
project code shows in Zotero. The list comes from
catalogues/gold_v2_manifest.csv (written by R/08_quality/select_gold_v2.py).

  python -I zotero_pilot_v2.py          dry run: prints what would change
  python -I zotero_pilot_v2.py --write
"""
import csv, io, json, os, re, sys, urllib.request

GL = r"C:\Users\mlolita\OneDrive - CGIAR\WP2_Evidence Synthesis\Grey Literature"
MAN = os.path.join(GL, "07_Pipeline", "catalogues", "gold_v2_manifest.csv")
NAME = "pilot v2"
WRITE = "--write" in sys.argv


def env(name):
    if os.environ.get(name):
        return os.environ[name]
    for p in (os.path.join(os.environ.get("OneDrive", ""), "Documents", ".Renviron"),
              os.path.join(os.environ.get("USERPROFILE", ""), "Documents", ".Renviron"),
              os.path.join(os.environ.get("USERPROFILE", ""), ".Renviron")):
        if os.path.exists(p):
            for line in io.open(p, encoding="utf-8"):
                m = re.match(r"\s*%s\s*=\s*\"?([^\"\n]*)\"?" % name, line)
                if m:
                    return m.group(1).strip()
    return ""


BASE = "https://api.zotero.org/%s/%s" % (env("ZOTERO_LIBRARY_TYPE") or "groups", env("ZOTERO_LIBRARY_ID"))
H = {"Zotero-API-Key": env("ZOTERO_API_KEY"), "Zotero-API-Version": "3"}


def call(method, path, body=None, extra=None):
    data = None if body is None else json.dumps(body).encode("utf-8")
    h = dict(H, **(extra or {}))
    if data is not None:
        h["Content-Type"] = "application/json"
    req = urllib.request.Request(BASE + path, data=data, headers=h, method=method)
    with urllib.request.urlopen(req, timeout=60) as r:
        txt = r.read().decode("utf-8")
        return r.status, (json.loads(txt) if txt.strip() else None)


rows = list(csv.DictReader(io.open(MAN, encoding="utf-8-sig")))
print("manifest: %d documents, %d projects" % (len(rows), len({r["code"] for r in rows})))

# collection
cols, start = [], 0
while True:
    _, js = call("GET", "/collections?limit=100&start=%d" % start)
    cols += js
    start += 100
    if len(js) < 100:
        break
hit = [c for c in cols if c["data"]["name"] == NAME and not c["data"].get("parentCollection")]
if hit:
    ckey = hit[0]["key"]
    print("collection exists:", NAME, ckey)
elif WRITE:
    _, js = call("POST", "/collections", [{"name": NAME}])
    ckey = js["successful"]["0"]["key"]
    print("collection created:", NAME, ckey)
else:
    ckey = "(new)"
    print("would create collection:", NAME)

# items
done = 0
for r in rows:
    k = r["zotero_item"]
    _, it = call("GET", "/items/%s" % k)
    d = it["data"]
    tag = "pilot v2: %s" % r["code"]
    tags = d.get("tags", [])
    cols_now = d.get("collections", [])
    need_tag = tag not in [t["tag"] for t in tags]
    need_col = ckey not in cols_now
    print("%s %-6s %s | %s%s" % (r["code"], k, (d.get("title") or "")[:70],
                                 "add to collection " if need_col else "",
                                 "add tag" if need_tag else ""))
    if WRITE and (need_tag or need_col):
        patch = {}
        if need_col:
            patch["collections"] = cols_now + [ckey]
        if need_tag:
            patch["tags"] = tags + [{"tag": tag}]
        st, _ = call("PATCH", "/items/%s" % k, patch, {"If-Unmodified-Since-Version": str(it["version"])})
        done += st in (200, 204)
print("written: %d items" % done if WRITE else "dry run: nothing written (add --write)")
