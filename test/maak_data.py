"""Maakt test/data.json: verzonnen testdata voor test/voorkant.py.

De repo is openbaar, dus hier staat geen echte data uit de database in: alle berichten zijn verzonnen en
de tarieven zijn willekeurig (vaste seed, dus elke keer hetzelfde). De vorm is wel gelijk aan de echte tabellen
en database-functies, zodat de site alle blokken toont.
"""
import json, os, random
from datetime import date, datetime, timedelta, timezone

random.seed(7)
UIT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "data.json")
PAGS = ["nhg_5", "nhg_10", "nhg_20", "ltv100_10"]
NAMEN = ["Centraal Beheer", "Syntrus", "Attens", "Argenta", "Vista", "Aanbieder A", "Aanbieder B", "Aanbieder C",
         "Aanbieder D", "Aanbieder E", "Aanbieder F", "Aanbieder G", "Aanbieder H", "Aanbieder I", "Aanbieder J",
         "Aanbieder K", "Aanbieder L", "Aanbieder M", "Aanbieder N", "Aanbieder O"]
EIGEN = [("Centraal Beheer", "eigen", 1), ("Syntrus", "eigen", 2), ("Attens", "eigen", 3), ("Argenta", "volgen", 4), ("Vista", "volgen", 5)]
SOORT = {n: s for n, s, _ in EIGEN}
LABELS = [["Hypo"], ["Hypo", "Board"], ["Digi"], ["Digi", "Board"], ["Board"], ["Hypo", "Digi"]]


def werkdagen(van, tot):
    d = van
    while d <= tot:
        if d.weekday() < 5:
            yield d
        d += timedelta(days=1)


def ts(d, h, m=0):
    return datetime(d.year, d.month, d.day, h - 1, m, tzinfo=timezone.utc).isoformat()


# ---------- tarieven en kerncijfers
dagen = list(werkdagen(date(2026, 10, 26), date(2026, 12, 4)))
basis = {n: 4.10 + random.random() * 0.35 for n in NAMEN}
tarief_dag = []
stand = {}
for d in dagen[-10:]:
    for n in NAMEN:
        if random.random() < 0.25:
            basis[n] += random.choice([-0.05, -0.04, -0.03, 0.02])
        for p, extra in zip(PAGS, [-0.05, 0.0, 0.18, 0.30]):
            if n == "Centraal Beheer" and p == "nhg_20":
                continue  # niet elke aanbieder staat in elke lijst
            t = round(basis[n] + extra, 2)
            tarief_dag.append({"datum": d.isoformat(), "pagina": p, "naam": n, "tarief": t, "peil": (d - timedelta(days=1)).isoformat()})
            stand[(d.isoformat(), p, n)] = t

kerncijfers = []
swap = 3.42
for i, d in enumerate(dagen):
    swap = round(swap + random.choice([-0.03, -0.02, 0, 0.01, 0.03]), 2)
    rente = round(4.58 - i * 0.004 + random.choice([0, 0.01]), 2)
    rijen = sorted(((n, round(basis[n] + random.random() * 0.05, 2)) for n in NAMEN), key=lambda x: x[1])
    ltv = sorted(((n, round(v + 0.3, 2)) for n, v in rijen), key=lambda x: x[1])
    kerncijfers.append({
        "datum": d.isoformat(), "rente10_ltv100": rente, "rente_peil": d.isoformat(), "swap10": swap, "swap_slot": d.isoformat(),
        "marge_bp": round((rente - swap) * 100), "top5_stand": d.isoformat(), "top5_nhg": [list(x) for x in rijen[:5]],
        "top5_ltv": [list(x) for x in ltv[:5]],
        "curve": {"nu": [4.08, 4.12, 4.33], "bron": "moneywise", "peil": d.isoformat(), "week": [4.11, 4.15, 4.38], "week_peil": (d - timedelta(days=7)).isoformat()},
        "bronnoot": "Testdata.", "created_at": ts(d, 7, 15), "verouderd": ["top5_nhg"] if i == 12 else []})


def positie(d):
    nu = d.isoformat()
    datums = sorted({r["datum"] for r in tarief_dag if r["datum"] <= nu})
    if not datums:
        return {"datum": None, "rijen": []}
    nu = datums[-1]
    week = (date.fromisoformat(nu) - timedelta(days=7)).isoformat()
    vorig = max((x for x in datums if x <= week), default=None)  # stand van een week eerder
    rijen = []
    for n, s, _ in EIGEN:
        for p in PAGS:
            if (nu, p, n) not in stand:
                continue
            lijst = sorted(v for (dd, pp, _), v in stand.items() if dd == nu and pp == p)
            t = stand[(nu, p, n)]
            o = stand.get((vorig, p, n))
            oud = sorted(v for (dd, pp, _), v in stand.items() if dd == vorig and pp == p)
            rijen.append({"naam": n, "soort": s, "pagina": p, "tarief": t, "rang": lijst.index(t) + 1, "van": len(lijst),
                          "tot1": round((t - lijst[0]) * 100), "tot5": round((t - lijst[4]) * 100),
                          "oud_rang": oud.index(o) + 1 if o else None, "oud": o, "stap": round((t - o) * 100) if o else None})
    return {"datum": nu, "rijen": rijen}


def matrix(d, soort):
    datums = sorted({r["datum"] for r in tarief_dag if r["datum"] <= d.isoformat()})
    if len(datums) < 2:
        return {"van": None, "tot": None, "rijen": []}
    nu = datums[-1]
    van = datums[-2] if soort == "dag" else max([x for x in datums if x <= (d - timedelta(days=7)).isoformat()] or [datums[0]])
    rijen = [{"naam": n, "pagina": p, "tarief": t, "stap": round((t - stand[(van, p, n)]) * 100) if (van, p, n) in stand else None, "soort": SOORT.get(n)}
             for (dd, p, n), t in sorted(stand.items()) if dd == nu]
    return {"van": van, "tot": nu, "rijen": rijen}


def peloton(d, pag, terug):
    """Zelfde vorm als de database-functie peloton(datum, pagina, terug)."""
    datums = sorted({r["datum"] for r in tarief_dag if r["datum"] <= d})
    if not datums:
        return {"pagina": pag, "rijen": []}
    nu = datums[-1]
    oud_d = max([x for x in datums if x <= (date.fromisoformat(nu) - timedelta(days=terug)).isoformat()] or [None], key=lambda x: x or "")
    lijst = sorted((v, n) for (dd, pp, n), v in stand.items() if dd == nu and pp == pag)
    oud = sorted((v, n) for (dd, pp, n), v in stand.items() if dd == oud_d and pp == pag) if oud_d else []
    rang = lambda l, v: 1 + sum(1 for x, _ in l if x < v)
    oudm = {n: v for v, n in oud}
    def sinds(n):
        s_ = nu
        for x in reversed(datums):
            if stand.get((x, pag, n)) == stand[(nu, pag, n)]:
                s_ = x
            else:
                break
        return ts(date.fromisoformat(s_), 7, 30)
    rijen = [{"naam": n, "label": SOORT.get(n), "tarief": v, "product": "", "rang": rang(lijst, v), "van": len(lijst),
              "tot1": round((v - lijst[0][0]) * 100), "tot5": round((v - lijst[4][0]) * 100),
              "oud": oudm.get(n), "oud_rang": rang(oud, oudm[n]) if n in oudm else None, "sinds": sinds(n), "nieuw": False}
             for v, n in lijst]
    return {"pagina": pag, "moment": ts(date.fromisoformat(nu), 7, 30), "vergelijk": ts(date.fromisoformat(oud_d), 7, 30) if oud_d else None,
            "stand": (date.fromisoformat(nu) - timedelta(days=1)).isoformat(), "aanbieders": len(lijst),
            "kop": [lijst[0][0], lijst[4][0]], "laatste": {"at": ts(date.fromisoformat(nu), 7, 30), "fout": None}, "rijen": rijen}


def golven(tot, n_dagen, pag):
    """Zelfde vorm als de database-functie tarief_golven(tot, dagen, pagina)."""
    van = (date.fromisoformat(tot) - timedelta(days=n_dagen - 1)).isoformat()
    alle = sorted({r["datum"] for r in tarief_dag if r["datum"] <= tot})
    dagen = [x for x in alle if x >= van]
    per = {}
    for i, x in enumerate(alle):
        if i == 0 or x < van:
            continue
        vorig = alle[i - 1]
        for n in NAMEN:
            a, b = stand.get((vorig, pag, n)), stand.get((x, pag, n))
            if a is not None and b is not None and a != b:
                per.setdefault(n, []).append({"dag": x, "bp": round((b - a) * 100), "soort": "wijziging", "product": False,
                                              "onzeker": (date.fromisoformat(x) - date.fromisoformat(vorig)).days > 1,
                                              "van": ts(date.fromisoformat(vorig), 7, 30), "om": ts(date.fromisoformat(x), 7, 30), "tarief": b})
    rijen = [{"naam": n, "label": SOORT.get(n), "nu": stand.get((dagen[-1], pag, n)) if dagen else None,
              "eerste": per[n][0]["om"] if n in per else None, "totaal": sum(s_["bp"] for s_ in per.get(n, [])), "stappen": per.get(n, [])}
             for n in NAMEN if dagen and (dagen[-1], pag, n) in stand]
    rijen.sort(key=lambda r: (r["eerste"] is None, r["eerste"] or "", r["totaal"], r["naam"]))
    dag_rij = [{"dag": x, "metingen": 1, "omlaag": sum(1 for r in rijen for s_ in r["stappen"] if s_["dag"] == x and s_["bp"] < 0),
                "omhoog": sum(1 for r in rijen for s_ in r["stappen"] if s_["dag"] == x and s_["bp"] > 0)} for x in dagen]
    ks = [k for k in kerncijfers if k["datum"] <= tot]
    sw = [{"datum": k["datum"], "swap": k["swap10"], "stap": round((k["swap10"] - ks[i - 1]["swap10"]) * 100) if i else None}
          for i, k in enumerate(ks) if k["datum"] >= van]
    return {"pagina": pag, "van": van, "tot": tot, "dagen": dag_rij, "swap": sw, "rijen": rijen}


# ---------- edities en berichten
editions, items = [], []
CATS = ["Markt & onderzoek", "Geldverstrekkers & producten", "Technologie & AI"]
nr = 1000


def bericht(ed, sectie, pos, kop=True, cat=None):
    global nr
    nr += 1
    d = date.fromisoformat(ed["datum"])
    nd = d - timedelta(days=1 if pos % 3 == 0 else 0)
    items.append({
        "id": nr, "edition_id": ed["id"], "sectie": sectie, "categorie": cat or CATS[pos % 3], "positie": pos,
        "kop": f"Testbericht {nr}: voorbeeldkop over de hypotheekmarkt" if kop else None,
        "zin": f"Dit is verzonnen testbericht {nr} van {d.isoformat()}. Een geldverstrekker past de acceptatievoorwaarden aan "
               f"en adviseurs krijgen meer ruimte bij NHG-aanvragen. De tekst is lang genoeg om over twee regels te lopen.",
        "waarom": "Voorbeeld van een toelichting waarom dit bericht relevant is." if sectie == "top" else None,
        "impact": "Voorbeeld van de impact op acceptatie en advies." if sectie == "toezicht" else None,
        "labels": LABELS[pos % len(LABELS)], "bron_naam": "Voorbeeldbron", "bron_url": f"https://example.org/bericht/{nr}",
        "created_at": ed["created_at"], "item_key": f"k{nr}", "nieuws_datum": nd.isoformat(), "herkomst": "feed"})


for d in werkdagen(date(2026, 12, 1), date(2026, 12, 4)):
    ed = {"id": f"dag-{d.isoformat()}", "soort": "dag", "datum": d.isoformat(), "periode": f"{d.day - 1}/12 07:00 t/m {d.day}/12 07:00",
          "onderwerp": None, "watch": [{"naam": "Argenta", "tekst": "Testtekst watchlist: geen nieuwe tariefkaart.", "richting": None, "per": None, "bron": ["Argenta", "https://example.org/argenta"]},
                                       {"naam": "Vista", "tekst": "Testtekst watchlist: tarieven verlaagd met 0,05.", "richting": "down", "per": f"{d.day}/12", "bron": ["Vista", "https://example.org/vista"]}],
          "rente_wijzigingen": [{"verstrekker": "Aanbieder A", "richting": "down", "tekst": "NHG 10j −0,04", "datum": f"{d.day}/12"}],
          "vooruitzicht": {"tekst": "Testtekst vooruitzicht: de swaprente steeg licht; verstrekkers volgen mogelijk.", "bron": ["Voorbeeldbron", "https://example.org/swap"]},
          "duiding": [], "agenda": [], "vooruitblik": [],
          "niet_gevonden": "Testnotitie van de run: een bronpagina gaf 404.", "basis": None, "mail_verzonden_at": None, "created_at": ts(d, 6, 56)}
    editions.append(ed)
    for p in range(3):
        bericht(ed, "top", p)
    for p in range(3, 7):
        bericht(ed, "nieuws", p, kop=p % 2 == 0)
    bericht(ed, "toezicht", 7, kop=False, cat="Toezicht AFM")
    bericht(ed, "bedrijf", 8, kop=False, cat="Stater")

for d in [date(2026, 11, 27), date(2026, 12, 4)]:
    ed = {"id": f"week-{d.isoformat()}", "soort": "week", "datum": d.isoformat(), "periode": f"week tot {d.isoformat()}", "onderwerp": None,
          "watch": [], "rente_wijzigingen": [], "vooruitzicht": None,
          "duiding": [{"tekst": "Testtekst weekduiding: de rente daalt en de marge staat onder druk.", "labels": ["Hypo", "Board"]}],
          "agenda": [{"datum": "17/12", "instantie": "ECB", "tekst": "Testagenda: rentebesluit.", "labels": ["Hypo"]},
                     {"datum": "1/1", "instantie": "NHG", "tekst": "Testagenda: nieuwe normen gaan in.", "labels": ["Hypo"]}],
          "vooruitblik": [], "niet_gevonden": None, "basis": "Testbasis: opgebouwd uit de dagedities.", "mail_verzonden_at": None, "created_at": ts(d, 9, 5)}
    editions.append(ed)
    for p in range(5):
        bericht(ed, "top", p)
    for p in range(5, 9):
        bericht(ed, "nieuws", p, kop=p % 2 == 0)

dag_eds = [e for e in editions if e["soort"] == "dag"]
week_eds = [e for e in editions if e["soort"] == "week"]


def binnenkort(d):
    return [{"datum": "2026-12-17", "instantie": "ECB", "tekst": "Testagenda: rentebesluit.", "labels": ["Hypo"]},
            {"datum": "2027-01-01", "instantie": "NHG", "tekst": "Testagenda: nieuwe normen gaan in.", "labels": ["Hypo"]}]


def eerdere_top(d):
    eds = sorted([e for e in dag_eds if e["datum"] < d], key=lambda e: e["datum"], reverse=True)[:3]
    return [{"datum": e["datum"], "id": i["id"], "kop": i["kop"], "zin": i["zin"], "labels": i["labels"]}
            for e in eds for i in items if i["edition_id"] == e["id"] and i["sectie"] == "top"]


# ---------- dossiers (verzonnen)
DOSSIERS = [
    ("test-normen", "Testdossier normen", "Verzonnen dossier over nieuwe normen voor het volgende jaar.", ["Hypo", "Board"], "besloten"),
    ("test-ai", "Testdossier AI", "Verzonnen dossier over AI in acceptatie en advies.", ["Digi", "Board"], "loopt"),
    ("test-keten", "Testdossier keten", "Verzonnen dossier over overnames in de keten.", ["Board"], "loopt"),
    ("test-advies", "Testdossier advies", "Verzonnen dossier over het adviesvak.", ["Hypo"], "rustig"),
]
ROLLEN = ["besluit", "standpunt", "cijfers", "aankondiging", "ontwikkeling"]
dag_items = [i for i in items if i["edition_id"].startswith("dag-")]
dossier_items, dossier_momenten, detail, lijst = [], [], {}, []
for k, (slug, titel, kern, labels, status) in enumerate(DOSSIERS):
    mijn = [i for n, i in enumerate(dag_items) if n % 4 == k or n % 7 == k]
    for n, i in enumerate(mijn):
        dossier_items.append({"item_id": i["id"], "uitgesloten": False, "dossiers": {"slug": slug, "titel": titel}})
    eds = {e["id"]: e for e in editions}
    its = [{**i, "rol": ROLLEN[n % 5], "koppeling": "regel", "ed_datum": eds[i["edition_id"]]["datum"], "ed_soort": "dag"} for n, i in enumerate(mijn)]
    mom = [{"datum": "2026-11-20", "label": None, "titel": f"Voorbeeldbesluit {titel.lower()}", "soort": "besluit", "zeker": True, "item_id": None, "bron_url": None},
           {"datum": its[0]["nieuws_datum"], "label": None, "titel": "Voorbeeldmoment bij een bericht", "soort": "publicatie", "zeker": True, "item_id": its[0]["id"], "bron_url": None},
           {"datum": f"2027-0{k + 1}-15", "label": None, "titel": f"Voorbeeld: regel gaat in ({k + 1})", "soort": "ingang", "zeker": True, "item_id": None, "bron_url": None},
           {"datum": "2027-03-01", "label": "maart 2027", "titel": "Voorbeeld: datum nog onzeker", "soort": "deadline", "zeker": False, "item_id": None, "bron_url": None},
           {"datum": "2028-12-31", "label": "eind 2028", "titel": "Voorbeeld: horizon ver weg", "soort": "horizon", "zeker": False, "item_id": None, "bron_url": None}]
    for m in mom:
        if m["datum"] > "2026-12-07":
            dossier_momenten.append({"datum": m["datum"], "datum_label": m["label"], "titel": m["titel"], "soort": m["soort"], "zeker": m["zeker"], "dossiers": {"slug": slug, "titel": titel}})
    stand_t = ts(date(2026, 12, 3), 12)
    dos = {"slug": slug, "titel": titel, "kern": kern, "labels": labels, "status": status,
           "stand": "Verzonnen stand van zaken voor de visuele test. Er gebeurde het een en ander; de tekst loopt over een paar regels zodat de opmaak zichtbaar wordt. Daarna volgde nog een voorbeeldbesluit.",
           "betekenis": "Verzonnen duiding: wat dit voor de eigen labels zou kunnen betekenen.",
           "open_vragen": ["Verzonnen open vraag één?", "Verzonnen open vraag twee?"], "spelers": ["Voorbeeldbank", "Toezichthouder", "Testbranche"],
           "volgorde": k + 1, "actief": True, "stand_bijgewerkt": stand_t, "stand_door": "testdata", "created_at": stand_t}
    detail[slug] = {"dossier": dos, "items": sorted(its, key=lambda x: (x["nieuws_datum"], x["id"])), "momenten": mom, "linkedin": [],
                    "verwant": [{"slug": DOSSIERS[(k + 1) % 4][0], "titel": DOSSIERS[(k + 1) % 4][1], "n": 2}]}
    weken = [0, 0, 0, 0, 0, 0, 1, 2, k, 3, 1, 2]
    lijst.append({**{x: dos[x] for x in ("slug", "titel", "kern", "labels", "status", "spelers", "stand_bijgewerkt")}, "n": len(its), "n7": [3, 0, 2, 1][k], "score": len(its) + 3 * [3, 0, 2, 1][k],
                  "eerste": its[0]["nieuws_datum"], "laatste": its[-1]["nieuws_datum"], "nieuw_na_stand": 1, "weken": weken,
                  "recent": [{"id": i["id"], "datum": i["nieuws_datum"], "kop": i["kop"] or i["zin"][:90]} for i in its[-2:]],
                  "volgende": {"datum": f"2027-0{k + 1}-15", "label": None, "titel": f"Voorbeeld: regel gaat in ({k + 1})", "soort": "ingang", "zeker": True}})

lijst.sort(key=lambda d: (-d["score"], d["titel"]))

data = {
    "tables": {"editions": editions, "items": items, "kerncijfers": kerncijfers, "tarief_dag": tarief_dag,
               "eigen_labels": [{"naam": n, "soort": s, "volgorde": v} for n, s, v in EIGEN],
               "linkedin_posts": [], "linkedin_accounts": [], "linkedin_runs": [],
               "dossiers": [{"slug": d["dossier"]["slug"], "stand": d["dossier"]["stand"], "betekenis": d["dossier"]["betekenis"],
                             "open_vragen": d["dossier"]["open_vragen"], "stand_bijgewerkt": d["dossier"]["stand_bijgewerkt"], "actief": True} for d in detail.values()],
               "dossier_items": dossier_items, "dossier_momenten": sorted(dossier_momenten, key=lambda m: m["datum"])},
    "rpc": {
        "onze_positie": {"per": "p_datum", "waarden": {e["datum"]: positie(date.fromisoformat(e["datum"])) for e in editions}},
        "rente_matrix": {"per": ["p_datum", "p_soort"], "waarden": {f'{e["datum"]}|{s}': matrix(date.fromisoformat(e["datum"]), s) for e in editions for s in ("dag", "week")}},
        "binnenkort": {"per": "p_datum", "waarden": {e["datum"]: binnenkort(e["datum"]) for e in editions}},
        "verantwoording": {"per": "p_datum", "waarden": {e["datum"]: {"beoordeeld": 24, "bronnen": 8, "opgenomen": 9, "bijgewerkt": e["created_at"]} for e in dag_eds}},
        "eerdere_top": {"per": "p_datum", "waarden": {e["datum"]: eerdere_top(e["datum"]) for e in dag_eds}},
        "linkedin_week": [],
        "dossiers_lijst": lijst,
        "dossier_detail": {"per": "p_slug", "waarden": detail},
        "peloton": {"per": ["p_datum", "p_pagina", "p_terug"],
                    "waarden": {f'{e["datum"]}|{p}|{t}': peloton(e["datum"], p, t) for e in editions for p in PAGS for t in (1, 7, 30)}},
        "tarief_golven": {"per": ["p_tot", "p_dagen", "p_pagina"],
                          "waarden": {f'{e["datum"]}|14|{p}': golven(e["datum"], 14, p) for e in editions for p in PAGS},
                          "standaard": golven("2026-12-04", 30, "nhg_10")},
    },
    "schermen": [["dag", "#dag/2026-12-03"], ["week", "#week/2026-12-04"], ["rentes", "#rentes/2026-12-04"], ["zoek", "#zoek/NHG"], ["archief", "#archief"],
                 ["dossiers", "#dossiers"], ["dossier", "#dossiers/test-ai"]],
}
json.dump(data, open(UIT, "w"), ensure_ascii=False, indent=1)
print(f"{UIT}: {len(editions)} edities, {len(items)} berichten, {len(kerncijfers)} kerncijfers, {len(tarief_dag)} tarieven")
