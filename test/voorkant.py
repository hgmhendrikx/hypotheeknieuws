"""Visuele test van de website, zonder in te loggen en zonder de echte database.

De echte bestanden uit deze repo worden geladen in een headless Chromium. Supabase wordt nagebootst:
een nep-sessie in localStorage en een kleine PostgREST-imitatie die rijen uit een JSON-bestand teruggeeft.
Per weergave komt er een schermafdruk op desktop (1280 px) en telefoon (390 px), en de test faalt bij
fouten in de console of als een pagina "Er ging iets mis" toont.

Gebruik:
  pip install playwright && playwright install chromium
  python3 test/voorkant.py                       # nepdata uit test/data.json, afdrukken in test/uit/
  python3 test/voorkant.py --data echt.json      # eigen dump in hetzelfde formaat (niet committen: de repo is openbaar)

Formaat van het databestand:
  {"tables": {"editions": [...], "items": [...], ...},
   "rpc": {"onze_positie": {"per": "p_datum", "waarden": {"2026-12-03": {...}}}, "linkedin_week": [...], ...},
   "schermen": [["dag", "#dag/2026-12-03"], ...]}
"""
import argparse, base64, json, os, re, sys, time
from urllib.parse import urlparse, parse_qsl, unquote
from playwright.sync_api import sync_playwright

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REF = re.search(r"https://(\w+)\.supabase\.co", open(os.path.join(ROOT, "config.js")).read()).group(1)

ap = argparse.ArgumentParser()
ap.add_argument("--data", default=os.path.join(ROOT, "test", "data.json"))
ap.add_argument("--uit", default=os.path.join(ROOT, "test", "uit"))
args = ap.parse_args()
os.makedirs(args.uit, exist_ok=True)
D = json.load(open(args.data))
T = D["tables"]
RPC = D.get("rpc", {})


def flt(rows, params):
    out = list(rows)
    order = None; limit = None
    for k, v in params:
        if k in ("select", "offset", "columns"):
            continue
        if k == "order":
            order = v; continue
        if k == "limit":
            limit = int(v); continue
        if k == "or":
            continue  # tekstzoeken in archief/LinkedIn: niet nagebootst, alles door
        op, _, val = v.partition(".")
        get = lambda r: r.get(k)
        if op == "eq":
            out = [r for r in out if str(get(r)).lower() == val.lower()]
        elif op == "lte":
            out = [r for r in out if get(r) is not None and str(get(r)) <= val]
        elif op == "gt":
            out = [r for r in out if get(r) is not None and str(get(r)) > val]
        elif op == "in":
            want = {x.strip('"') for x in val.strip("()").split(",")}
            out = [r for r in out if str(get(r)) in want]
        elif op == "gte":
            out = [r for r in out if get(r) is not None and str(get(r)) >= val]
        elif op == "cs":
            want = set(val.strip("{}").split(","))
            out = [r for r in out if want <= set(get(r) or [])]
        elif op == "is":
            out = [r for r in out if (get(r) is None) == (val == "null")]
        elif op == "not":
            out = [r for r in out if get(r) is not None]
    if order:
        for part in reversed(order.split(",")):
            col, *rest = part.split(".")
            desc = "desc" in rest
            out.sort(key=lambda r: (r.get(col) is None, r.get(col) if r.get(col) is not None else ""), reverse=desc)
    if limit:
        out = out[:limit]
    return out


def rpc(name, body):
    if name == "zoek_items":  # eenvoudige nabootsing: woord moet in kop of zin voorkomen
        q = (body.get("p_q") or "").lower()
        eds = {e["id"]: e for e in T.get("editions", [])}
        res = []
        for i in T.get("items", []):
            e = eds.get(i["edition_id"])
            if e and q and (q in (i.get("zin") or "").lower() or q in (i.get("kop") or "").lower()):
                res.append({**i, "datum": e["datum"], "soort": e["soort"], "rang": 0.1})
        return sorted(res, key=lambda r: r["datum"], reverse=True)[: body.get("p_n", 60)]
    if name == "samenvattingen":  # verzonnen lange samenvatting bij elk even bericht
        uit = []
        for u in body.get("p_urls") or []:
            nr = u.rstrip("/").rsplit("/", 1)[-1]
            if nr.isdigit() and int(nr) % 2 == 0:
                alinea = ("Dit is een verzonnen lange samenvatting van testbericht " + nr + ". " + "Een geldverstrekker verruimt de acceptatie en licht toe waarom. " * 6).strip()
                uit.append({"url": u, "tekst": alinea + "\n\n" + "De reacties in de markt zijn gemengd en de vervolgstappen volgen in het voorjaar. " * 3,
                            "feiten": ["Verzonnen: 1,2 miljard euro aan aanvragen", "Verzonnen: ingangsdatum 1 februari 2027"],
                            "partijen": [{"naam": "Voorbeeldbank", "standpunt": "ziet ruimte voor meer maatwerk"}, {"naam": "Voorbeeldbond", "standpunt": "is kritisch"}],
                            "vervolg": [{"datum": "2027-02-01", "tekst": "nieuwe voorwaarden gaan in"}, {"datum": None, "tekst": "evaluatie later in 2027"}],
                            "basis": "artikel" if int(nr) % 4 == 0 else "intro", "woorden": 196, "gemaakt_at": "2026-12-08T10:00:00Z"})
        return uit
    v = RPC.get(name)
    if isinstance(v, dict) and "per" in v:  # "per": "p_datum" of ["p_datum", "p_soort"] -> sleutel "2026-12-03|dag"
        per = v["per"] if isinstance(v["per"], list) else [v["per"]]
        return v["waarden"].get("|".join(str(body.get(k)) for k in per), v.get("standaard"))
    return v


def handle(route, request):
    u = urlparse(request.url)
    path = u.path
    if path.startswith("/auth/v1"):
        return route.fulfill(status=200, content_type="application/json", body=json.dumps({"id": "u1", "email": "test@hypotheekmarkt.nl"}))
    m = re.match(r"/rest/v1/rpc/(\w+)", path)
    if m:
        body = json.loads(request.post_data or "{}")
        return route.fulfill(status=200, content_type="application/json", body=json.dumps(rpc(m.group(1), body)))
    m = re.match(r"/rest/v1/(\w+)", path)
    if not m:
        return route.fulfill(status=404, body="")
    rows = T.get(m.group(1), [])
    if m.group(1) == "items" and "editions!inner" in unquote(u.query):  # archief: editie meeleveren zoals PostgREST
        eds = {e["id"]: e for e in T.get("editions", [])}
        rows = [{**i, "editions": {"datum": eds[i["edition_id"]]["datum"], "soort": eds[i["edition_id"]]["soort"]}} for i in rows if i["edition_id"] in eds]
    res = flt(rows, parse_qsl(u.query))
    if "vnd.pgrst.object" in request.headers.get("accept", ""):
        if not res:
            return route.fulfill(status=406, content_type="application/json",
                                 body=json.dumps({"code": "PGRST116", "details": "The result contains 0 rows", "hint": None, "message": "JSON object requested, multiple (or no) rows returned"}))
        return route.fulfill(status=200, content_type="application/json", body=json.dumps(res[0]))
    return route.fulfill(status=200, content_type="application/json", body=json.dumps(res))


CT = {"html": "text/html", "js": "application/javascript", "css": "text/css"}


def site(route, request):
    p = unquote(urlparse(request.url).path).lstrip("/") or "index.html"
    f = os.path.realpath(os.path.join(ROOT, p))
    if not f.startswith(ROOT + os.sep) or not os.path.isfile(f):
        return route.fulfill(status=404, body="")
    route.fulfill(status=200, content_type=CT.get(p.rsplit(".", 1)[-1], "application/octet-stream"), body=open(f, "rb").read())


def b64(o):
    return base64.urlsafe_b64encode(json.dumps(o).encode()).decode().rstrip("=")


exp = int(time.time()) + 86400 * 30
jwt = b64({"alg": "HS256", "typ": "JWT"}) + "." + b64({"sub": "u1", "exp": exp, "role": "authenticated"}) + ".x"
session = {"access_token": jwt, "refresh_token": "r", "token_type": "bearer", "expires_in": 86400 * 30, "expires_at": exp,
           "user": {"id": "u1", "email": "test@hypotheekmarkt.nl", "aud": "authenticated", "role": "authenticated"}}

schermen = D.get("schermen") or [["dag", "#dag"], ["week", "#week"], ["rentes", "#rentes"], ["archief", "#archief"]]
formaten = [("desktop", 1280, 900), ("mobiel", 390, 844)]
fouten = []
with sync_playwright() as pw:
    br = pw.chromium.launch()
    for naam, hash_ in schermen + [["login", None]]:
        for fmt, w, h in formaten:
            ctx = br.new_context(viewport={"width": w, "height": h}, locale="nl-NL", timezone_id="Europe/Amsterdam")
            if hash_ is not None:
                ctx.add_init_script(f"localStorage.setItem('sb-{REF}-auth-token', {json.dumps(json.dumps(session))});")
            ctx.route(f"https://{REF}.supabase.co/**", handle)
            ctx.route("http://site.local/**", site)
            ctx.route(re.compile(r"^https?://(?!site\.local|" + REF + r"\.supabase\.co).*"), lambda r, q: r.abort())  # niets anders
            page = ctx.new_page()
            msgs = []
            page.on("console", lambda m: msgs.append(f"{m.type}: {m.text}") if m.type in ("error", "warning") else None)
            page.on("pageerror", lambda e: msgs.append(f"pageerror: {e}"))
            page.goto("http://site.local/index.html" + (hash_ or ""))
            page.wait_for_timeout(1500)
            bestand = os.path.join(args.uit, f"{naam}_{fmt}.png")
            page.screenshot(path=bestand, full_page=True)
            info = page.evaluate("""() => {
              const it = document.querySelector('.mainp .block .item, .wrap .item');
              return { hoogte: document.documentElement.scrollHeight,
                       eersteBericht: it ? Math.round(it.getBoundingClientRect().top + scrollY) : null,
                       fout: /Er ging iets mis/.test(document.body.innerText) }; }""")
            regel = f"{naam:10} {fmt:8} hoogte {info['hoogte']:5}  eerste bericht op {info['eersteBericht']} px"
            if info["fout"]:
                msgs.append("pagina toont 'Er ging iets mis'")
            if msgs:
                fouten.append(f"{naam} {fmt}: " + "; ".join(msgs))
                regel += "  FOUT: " + "; ".join(msgs)[:300]
            print(regel)
            ctx.close()
    br.close()

print(f"\nSchermafdrukken in {args.uit}")
if fouten:
    print("\nFOUTEN:\n" + "\n".join(fouten))
    sys.exit(1)
print("Geen fouten.")
