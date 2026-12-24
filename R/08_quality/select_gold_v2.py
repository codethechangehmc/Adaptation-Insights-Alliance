"""Draw the gold set v2 (pilot v2) from the screened corpus, 17 Nov 2026.

Composition (decision of Lolita, 17 Nov 2026):
  8 projects in scope under screening v2, spread over the five sources that
    have in-scope documents: GEF 2, World Bank 2, AfDB 2, GCF 1, AF 1.
    One of them is a project with more than one document of different kinds
    (mid-term review + terminal evaluation or completion report); all its
    in-scope documents are included.
  1 document out of scope ONLY because the project started before 2015
    (the screener found it in on every other criterion).
  1 document out of scope ONLY on the intervention criterion (project started
    2015 or later, every other criterion passed).

Excluded from the draw: projects of the gold set v1, the holdout set and the
Charity pilot; duplicate copies (duplicates.csv, "_1" files); non-PDF files;
documents with no file attached in the Zotero library (the set is shared
through Zotero, collection "pilot v2").

Random, with a fixed seed, so the draw can be repeated exactly.
  python -I select_gold_v2.py           draw and print
  python -I select_gold_v2.py --write   also write catalogues/gold_v2_manifest.csv
"""
import csv, io, json, os, random, re, sys, urllib.request, collections

SEED = 20261117
GL = r"C:\Users\mlolita\OneDrive - CGIAR\WP2_Evidence Synthesis\Grey Literature"
PIPE = os.path.join(GL, "07_Pipeline")
DEC = os.path.join(PIPE, "catalogues", "screening", "decisions")
OUT = os.path.join(PIPE, "catalogues", "gold_v2_manifest.csv")
QUOTA = collections.OrderedDict([("gef", 2), ("worldbank", 2), ("afdb", 2), ("gcf", 1), ("af", 1)])
V2 = "screening v2 review: "


def rd(p):
    return list(csv.DictReader(io.open(p, encoding="utf-8-sig")))


L = rd(os.path.join(GL, "04_Screening", "scope_screen.csv"))
PS = {(r["source"], r["filename"]): r for r in rd(os.path.join(DEC, "project_start_years.csv"))}
OV = {(r["source"], r["filename"]): r for r in rd(os.path.join(DEC, "scope_screen_overrides.csv"))}
DUP = {r["drop_file"] for r in rd(os.path.join(DEC, "duplicates.csv"))}

# projects already used as test material
USED = {"worldbank P149269", "worldbank P132123", "worldbank P094183",            # gold v1 corpus copies
        "worldbank P147674", "worldbank P151869", "gef gef_4785", "gef gef_4645",  # holdout
        "af af_AF00000109", "gcf FP049", "af af_035MMLFR",
        "af af_033MMRFR", "gef gef_5902", "gcf FP072", "worldbank P129489",      # Charity pilot
        "worldbank P146930", "worldbank P127254", "worldbank P091979", "gef gef_9928"}
USED_FILE = re.compile(r"Cote_d_Ivoire_-_Agricultural_Infrastructure|Benin_-_Project_to_Support_Food_Production|"
                       r"Ethiopia-Drought_Resilience|Malawi_Emergency_Food_Production|cif_ppcr-evaluation-report|"
                       r"P147674|P151869|P149269|P132123|P094183|P129489|P127254|P091979|FP049|FP072", re.I)


def key(r):
    p = PS.get((r["source"], r["filename"]))
    return p["project"] if p and p["project"] else r["source"] + " " + r["filename"]


def usable(r):
    f = r["filename"]
    return (f.lower().endswith(".pdf") and f not in DUP and not re.search(r"_[0-9]\.pdf$", f)
            and key(r) not in USED and not USED_FILE.search(f))


def kind(f):
    f = f.lower()
    if re.search(r"mid.?term|interim", f):
        return "midterm"
    if re.search(r"terminal|final|completion|icr|pcr|ppe", f):
        return "final"
    return "other"


# ---- Zotero: which files are attached in the shared library (read only) ----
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


def zotero_files():
    base = "https://api.zotero.org/%s/%s" % (env("ZOTERO_LIBRARY_TYPE") or "groups", env("ZOTERO_LIBRARY_ID"))
    files, start = {}, 0
    while True:
        req = urllib.request.Request("%s/items?itemType=attachment&limit=100&start=%d&format=json" % (base, start),
                                     headers={"Zotero-API-Key": env("ZOTERO_API_KEY"), "Zotero-API-Version": "3"})
        with urllib.request.urlopen(req, timeout=60) as resp:
            js = json.loads(resp.read().decode("utf-8"))
            total = int(resp.headers.get("Total-Results", "0"))
        for it in js:
            fn = it["data"].get("filename") or ""
            if fn and it["data"].get("parentItem"):
                files[fn.lower()] = it["data"]["parentItem"]
        start += 100
        if start >= total or not js:
            break
    return files


ZF = zotero_files()
print("files attached in Zotero:", len(ZF))


def inz(r):
    return r["filename"].lower() in ZF


rng = random.Random(SEED)
picks = []


def add(role, rows, code):
    for r in rows:
        picks.append(dict(code=code, role=role, source=r["source"], project=key(r), filename=r["filename"],
                          folder=r["folder"], verdict_ruled=r["verdict_ruled"],
                          project_start_year=r["project_start_year"], doc_type=r["doc_type"],
                          zotero_item=ZF.get(r["filename"].lower(), ""), rule_applied=r["rule_applied"][:400]))


# 1. in scope, by project
ins = collections.defaultdict(list)
for r in L:
    if r["verdict_ruled"] == "in scope" and usable(r) and inz(r):
        ins[key(r)].append(r)
multi = sorted(k for k, v in ins.items() if {"midterm", "final"} <= {kind(x["filename"]) for x in v})
mk = rng.choice(multi)
quota = dict(QUOTA)
quota[ins[mk][0]["source"]] -= 1
chosen = [mk]
for src in QUOTA:
    pool = sorted(k for k, v in ins.items() if v[0]["source"] == src and k != mk)
    chosen += rng.sample(pool, quota[src])
for i, k in enumerate(chosen, 1):
    if k == mk:
        docs = sorted(ins[k], key=lambda x: (kind(x["filename"]) != "midterm", x["filename"]))
    else:
        docs = [sorted(ins[k], key=lambda x: (kind(x["filename"]) != "final", x["filename"]))[0]]
    add("in scope, several documents" if k == mk else "in scope", docs, "G2-%02d" % i)

# 2. out on start year only. Projects that started before 2015 were not re-read
#    on the other criteria in the v2 review; the screener's own verdict (in
#    scope on all of them) stands, with no person's correction on record.
yr = [r for r in L if usable(r) and inz(r) and r["verdict_ruled"] == "out of scope"
      and r["rule_applied"].startswith("timeframe: project started")
      and r["verdict"] == "in scope" and (r["source"], r["filename"]) not in OV]
add("out of scope: project started before 2015", [rng.choice(sorted(yr, key=lambda r: r["filename"]))], "G2-09")

# 3. out on intervention only, project started 2015 or later
OTHER = re.compile(r";\s*(scope|sector|source type|publication year)", re.I)


def iv_only(r):
    note = OV.get((r["source"], r["filename"]), {}).get("note", "").split(" | earlier")[0]
    note = re.sub(r"linked sector: [^.]*\. ", "", note)
    return note.startswith(V2 + "out on intervention") and not OTHER.search(note)


iv = [r for r in L if usable(r) and inz(r) and r["verdict_ruled"] == "out of scope"
      and r["project_start_year"].isdigit() and int(r["project_start_year"]) >= 2015 and iv_only(r)]
add("out of scope: intervention", [rng.choice(sorted(iv, key=lambda r: r["filename"]))], "G2-10")

print("pools: in-scope projects in Zotero %d (with a mid-term and a final document: %d), "
      "out on start only %d, out on intervention only %d" % (len(ins), len(multi), len(yr), len(iv)))
for p in picks:
    print("%s | %-42s | %-9s | start %-5s | %s" % (p["code"], p["role"], p["source"],
                                                   p["project_start_year"] or "-", p["filename"][:80]))
if "--write" in sys.argv:
    with io.open(OUT, "w", encoding="utf-8", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=list(picks[0].keys()), quoting=csv.QUOTE_ALL)
        w.writeheader()
        w.writerows(picks)
    print("written:", OUT)
