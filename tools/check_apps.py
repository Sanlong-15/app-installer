#!/usr/bin/env python3
"""Monthly app name check: are all winget IDs and Homebrew names in index.html still valid?
Writes app-check.json, which the page reads to warn about renamed or removed apps."""
import gzip, json, os, re, sys, io, sqlite3, tempfile, zipfile, urllib.request, urllib.error, datetime, concurrent.futures

TOKEN = os.environ.get("GITHUB_TOKEN", "")
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

def get(url, auth=False):
    req = urllib.request.Request(url, headers={"User-Agent": "app-installer-check", "Accept": "application/vnd.github+json", "Accept-Encoding": "gzip"})
    if auth and TOKEN: req.add_header("Authorization", "Bearer " + TOKEN)
    for _ in range(3):
        try:
            with urllib.request.urlopen(req, timeout=60) as r:
                data = r.read()
                return r.status, json.loads(gzip.decompress(data) if data[:2] == b"\x1f\x8b" else data)
        except urllib.error.HTTPError as e:
            if e.code == 404: return 404, None
            last = e
        except Exception as e: last = e
    raise RuntimeError(f"{url}: {last}")

def catalog():
    html = open(os.path.join(ROOT, "index.html"), encoding="utf-8").read()
    body = re.search(r"const CATALOG = (\{.*?\n\});", html, re.S).group(1)
    body = re.sub(r",(\s*[\]}])", r"\1", body)  # allow trailing commas
    rows = []
    for cat, items in json.loads(body).items():
        for r in items: rows.append({"name": r[0], "win": r[1], "brew": r[2]})
    return rows

API = "https://api.github.com/repos/microsoft/winget-pkgs/contents/manifests/"
_dir_cache = {}
def list_dir(path):
    if path not in _dir_cache:
        st, data = get(API + path, auth=True)
        _dir_cache[path] = {d["name"].lower(): d["name"] for d in (data or []) if d.get("type") == "dir"}
    return _dir_cache[path]

def winget_ok(pid):
    parts = pid.split(".")
    path = pid[0].lower() + "/" + "/".join(parts)
    st, _ = get(API + urllib.request.quote(path), auth=True)
    if st != 404: return True
    # winget IDs ignore upper/lower case: walk the folders case-insensitively
    cur = pid[0].lower()
    for p in parts:
        hit = list_dir(cur).get(p.lower())
        if not hit: return False
        cur += "/" + hit
    return True

def winget_index():
    """All winget IDs (lower case) from winget's own package index: one download instead of ~800 GitHub requests.
    Returns None if the index can't be read, then the GitHub check is used."""
    try:
        with urllib.request.urlopen("https://cdn.winget.microsoft.com/cache/source.msix", timeout=90) as r: data = r.read()
        db = zipfile.ZipFile(io.BytesIO(data)).read("Public/index.db")
        with tempfile.TemporaryDirectory() as d:
            f = os.path.join(d, "index.db"); open(f, "wb").write(db)
            con = sqlite3.connect(f)
            ids = {x[0].lower() for x in con.execute("select id from ids")}
            con.close()
        return ids if len(ids) > 5000 else None
    except Exception as e:
        print("winget index not readable, using GitHub instead:", e)
        return None

def choco_ok(pid):
    req = urllib.request.Request("https://community.chocolatey.org/api/v2/FindPackagesById()?id='" + pid + "'&$top=1", headers={"User-Agent": "app-installer-check"})
    for _ in range(3):
        try:
            with urllib.request.urlopen(req, timeout=30) as r: return b"<entry>" in r.read()
        except Exception as e: last = e
    print("Chocolatey did not answer for", pid, last)  # a network problem is not a missing app
    return True

def main():
    rows = catalog()
    problems, checked = [], 0
    store = re.compile(r"^[0-9A-Z]{12,14}$")
    choco = [r for r in rows if r["win"].startswith("choco:")]
    wins = [r for r in rows if r["win"] and r not in choco and not store.match(r["win"].split(" ")[0])]
    ids = winget_index()
    def ok_id(r):
        pid = r["win"].split(" ")[0]
        return pid.lower() in ids if ids else winget_ok(pid)
    with concurrent.futures.ThreadPoolExecutor(8) as ex:
        for r, ok in zip(wins, ex.map(ok_id, wins)):
            checked += 1
            if not ok: problems.append({"name": r["name"], "kind": "Windows (winget)", "id": r["win"], "note": "not found in winget any more (renamed or removed)"})
    with concurrent.futures.ThreadPoolExecutor(4) as ex:
        for r, ok in zip(choco, ex.map(lambda r: choco_ok(r["win"][6:]), choco)):
            checked += 1
            if not ok: problems.append({"name": r["name"], "kind": "Windows (Chocolatey)", "id": r["win"][6:], "note": "not found in Chocolatey any more"})
    # Mac App Store apps: still in the store?
    mas = [r for r in rows if r["brew"].startswith("mas:")]
    if mas:
        _, found = get("https://itunes.apple.com/lookup?country=us&id=" + ",".join(r["brew"][4:] for r in mas))
        there = {str(x["trackId"]) for x in found["results"]}
        for r in mas:
            checked += 1
            if r["brew"][4:] not in there: problems.append({"name": r["name"], "kind": "Mac (App Store)", "id": r["brew"][4:], "note": "not in the App Store any more"})
    # Mac installers from the maker's page: is there still a matching file?
    html = open(os.path.join(ROOT, "index.html"), encoding="utf-8").read()
    m = re.search(r"const MAC_DL = (\{.*\});\n", html); mac_dl = json.loads(m.group(1)) if m else {}
    def dl_ok(r):
        d = mac_dl.get(r["brew"][3:])
        if not d: return False
        if not d["src"].startswith("gh:"):
            req = urllib.request.Request(d["src"], method="HEAD", headers={"User-Agent": "Mozilla/5.0"})
            try: return urllib.request.urlopen(req, timeout=60).status == 200
            except urllib.error.HTTPError: return False
        _, rel = get("https://api.github.com/repos/" + d["src"][3:] + "/releases/latest", auth=True)
        names = [a["browser_download_url"] for a in (rel or {}).get("assets", [])]
        return all(any(re.search(p, n) for n in names) for p in (d.get("arm"), d.get("x64")) if p)
    dls = [r for r in rows if r["brew"].startswith("dl:")]
    with concurrent.futures.ThreadPoolExecutor(4) as ex:
        for r, ok in zip(dls, ex.map(dl_ok, dls)):
            checked += 1
            if not ok: problems.append({"name": r["name"], "kind": "Mac (maker's page)", "id": r["brew"][3:], "note": "installer not found on the maker's page"})
    _, casks = get("https://formulae.brew.sh/api/cask.json")
    _, forms = get("https://formulae.brew.sh/api/formula.json")
    names = {c["token"] for c in casks} | {f["name"] for f in forms}
    for f in forms: names |= set(f.get("aliases") or [])  # e.g. "python" -> python@3.x
    # Homebrew keeps listing an app after it switches it off, so look at the disable date too
    today = datetime.date.today().isoformat()
    off = {n: x for l, k in ((casks, "token"), (forms, "name")) for x in l if x.get("disabled") or (x.get("disable_date") or "9999") <= today for n in [x[k]]}
    renamed = {}
    for c in casks:
        for o in c.get("old_tokens") or []: renamed[o] = c["token"]
    for f in forms:
        for o in f.get("oldnames") or []: renamed[o] = f["name"]
    for r in rows:
        b = r["brew"]
        if not b or b.startswith(("mas:", "dl:")): continue
        b = b.split(":", 1)[1] if b.startswith("f:") else b  # f: marks a formula, the rest are casks
        checked += 1
        if b.count("/") == 2:  # formula from a maker's own Homebrew tap, e.g. hashicorp/tap/terraform
            o, t, f = b.split("/")
            if get(f"https://api.github.com/repos/{o}/homebrew-{t}/contents/Formula/{f}.rb", auth=True)[0] == 404: problems.append({"name": r["name"], "kind": "Mac (Homebrew)", "id": b, "note": "not found any more"})
            continue
        if b not in names:
            p = {"name": r["name"], "kind": "Mac (Homebrew)", "id": b, "note": "not found in Homebrew any more"}
            if b in renamed: p["note"] = "renamed"; p["new"] = renamed[b]
            problems.append(p)
        elif b in off:
            problems.append({"name": r["name"], "kind": "Mac (Homebrew)", "id": b, "note": "switched off by Homebrew, it will not install"})
    out = {"checked": datetime.date.today().isoformat(), "count": checked, "problems": problems}
    open(os.path.join(ROOT, "app-check.json"), "w").write(json.dumps(out, indent=1) + "\n")
    print(f"checked {checked}, problems {len(problems)}")
    for p in problems: print(" -", p)

if __name__ == "__main__": main()
