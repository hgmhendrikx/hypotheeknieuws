(() => {
const sb = window.supabase.createClient(CONFIG.SUPABASE_URL, CONFIG.SUPABASE_KEY);
const $ = (s) => document.querySelector(s);
const DAG = ["maandag","dinsdag","woensdag","donderdag","vrijdag","zaterdag","zondag"];
const DAGK = ["ma","di","wo","do","vr","za","zo"];
const MND = ["januari","februari","maart","april","mei","juni","juli","augustus","september","oktober","november","december"];
const PAGS = ["nhg_5", "nhg_10", "nhg_20", "ltv100_10"];
const PAG = { nhg_5: "NHG 5j", nhg_10: "NHG 10j", nhg_20: "NHG 20j", ltv100_10: "100% 10j" };
const LABELS = ["Hypo", "Digi", "Board"];

// ---------- helpers
const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) => ({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
const safeUrl = (u) => (/^https?:\/\//i.test(u || "") ? u : null);
const pc = (x) => (x == null ? "n.b." : Number(x).toFixed(2).replace(".", ","));
const bp = (x) => Math.round(x * 100);
const dm = (s) => (s ? `${+s.slice(8, 10)}/${+s.slice(5, 7)}` : "n.b.");
const dmy = (s) => (s ? `${+s.slice(8, 10)}/${+s.slice(5, 7)}/${s.slice(0, 4)}` : "n.b.");
const dObj = (s) => new Date(s + "T12:00:00");
const iso = (d) => d.toISOString().slice(0, 10);
const lang = (s) => { const d = dObj(s); return `${DAG[(d.getDay() + 6) % 7]} ${d.getDate()} ${MND[d.getMonth()]} ${d.getFullYear()}`; };
const kort = (s) => (s ? `${DAGK[(dObj(s).getDay() + 6) % 7]} ${dm(s)}` : "");
const weekNr = (s) => { const d = dObj(s); const t = new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate())); const n = t.getUTCDay() || 7; t.setUTCDate(t.getUTCDate() + 4 - n); return Math.ceil(((t - new Date(Date.UTC(t.getUTCFullYear(), 0, 1))) / 864e5 + 1) / 7); };
const pills = (ls) => (ls || []).map((l) => `<span class="pill ${esc(l)}">${esc(l)}</span>`).join("");
const src = (name, url) => { const u = safeUrl(url); return u ? `<a href="${esc(u)}" target="_blank" rel="noopener noreferrer">${esc(name || "bron")}</a>` : ""; };
const meta = (...a) => { const x = a.filter(Boolean).join(" · "); return x ? `<div class="meta">${x}</div>` : ""; };
const ARROW = { down: ["down", "▼"], up: ["up", "▲"], flat: ["flat", "▬"], mix: ["flat", "▼▲"], "?": ["flat", "?"] };
const ARROW_TXT = { down: "gedaald", up: "gestegen", flat: "gelijk", mix: "wisselend", "?": "onzeker" };
const arrow = (r, per) => { if (!r || !ARROW[r]) return ""; const [c, s] = ARROW[r]; return ` <span class="${c}"><span aria-hidden="true">${s}</span><span class="sr"> ${ARROW_TXT[r]}</span>${per ? " per " + esc(per) : ""}</span>`; };
const sg = (n) => (n > 0 ? "+" : n < 0 ? "−" : "±") + Math.abs(n);
const stapHtml = (n) => (n == null ? "" : n === 0 ? `<span class="flat">0</span>` : `<span class="${n < 0 ? "down" : "up"}">${sg(n)}</span>`);
const dl = (n) => n == null ? "vorige week n.b." : (n === 0 ? `<span aria-hidden="true">▬</span> gelijk` : `<span aria-hidden="true">${n > 0 ? "▲" : "▼"}</span> ${Math.abs(n)} bp<span class="sr"> ${n > 0 ? "hoger" : "lager"}</span>`) + " t.o.v. vorige week";
const mobiel = () => window.matchMedia("(max-width:760px)").matches;
const smal = () => window.matchMedia("(max-width:1099px)").matches; // rentepaneel staat boven het nieuws
// Voorkeuren per browser; kan ontbreken (privémodus), dan zonder geheugen verder
const pref = {
  get(k, d) { try { const v = localStorage.getItem("hm." + k); return v == null ? d : JSON.parse(v); } catch { return d; } },
  set(k, v) { try { localStorage.setItem("hm." + k, JSON.stringify(v)); } catch { /* geen opslag */ } },
};
const safe = (p) => Promise.resolve(p).then((r) => (r && r.error ? { data: null, error: r.error } : r)).catch((e) => ({ data: null, error: e }));

// Eén bericht. id maakt een eigen link en een deelknop mogelijk; labels maken filteren mogelijk.
const SHARE = new Map();
let DOSK = new Map(); // bericht-id -> [{slug, titel}] (dossierlabels in de dag- en weekweergave)
const dosChips = (id) => { const l = id && DOSK.get(Number(id)); return l ? `<div class="dchips">${l.map((d) => `<a class="dchip${volgt(d.slug) ? " volg" : ""}" href="#dossiers/${esc(d.slug)}" title="Open het dossier">${volgt(d.slug) ? "★ " : ""}${esc(d.titel)}</a>`).join("")}</div>` : ""; };
function item({ head, lead, text, sub, m, id, labels, extra, cls, url }) {
  const attrs = (id ? ` id="i${esc(id)}"` : "") + (labels && labels.length ? ` data-l="${esc(labels.join(" "))}"` : "");
  const share = id ? `<button type="button" class="share" data-id="${esc(id)}" aria-label="Kopieer link en tekst van dit bericht">Deel</button>` : "";
  const u = url || (id && SHARE.get(String(id)) || {}).bron_url;
  return `<div class="item${cls ? " " + cls : ""}"${attrs}>${share}${head ? `<div class="hd">${head}</div>` : ""}${lead ? `<b>${lead}</b> ` : ""}${esc(text)}${sub ? `<div class="why">${sub}</div>` : ""}${m || ""}${dosChips(id)}${ctxPlek(u)}${extra || ""}</div>`;
}

// ---------- lange samenvatting ("Meer context"), per artikel uit de database (artikel_samenvatting)
// item() zet een lege plek met de link; ctxVullen() haalt alle samenvattingen van het scherm in één keer op.
const CTX = new Map(); // url -> samenvatting of null (geen)
let ctxTermen = null;  // zoektermen op het zoekscherm: treffers markeren en het stuk openklappen
const ctxPlek = (u) => (safeUrl(u) ? `<div class="ctxp" data-url="${esc(u)}"></div>` : "");
function ctxHtml(c) {
  const mk = (t) => (ctxTermen ? hl(t, ctxTermen) : esc(t));
  const alineas = String(c.tekst || "").split(/\n\s*\n/).map((a) => a.trim()).filter(Boolean);
  const lijst = (kop, rijen) => (rijen.length ? `<div class="ctx-k">${kop}</div><ul>${rijen.join("")}</ul>` : "");
  const feiten = (c.feiten || []).filter((f) => typeof f === "string" && f.trim()).map((f) => `<li>${mk(f)}</li>`);
  const partijen = (c.partijen || []).filter((x) => x && x.naam).map((x) => `<li><b>${mk(x.naam)}</b>${x.standpunt ? `: ${mk(x.standpunt)}` : ""}</li>`);
  const vervolg = (c.vervolg || []).filter((x) => x && x.tekst).map((x) => `<li>${x.datum ? `<b>${esc(dmy(x.datum))}</b> ` : ""}${mk(x.tekst)}</li>`);
  const basis = c.basis === "intro" ? "alleen de titel en het intro (het artikel zelf was niet te lezen)" : "het hele artikel";
  return `<summary>Meer context <span class="small">· ${c.woorden || ""} woorden${c.basis === "intro" ? " · alleen intro" : ""}</span></summary>
    <div class="ctx-b">${alineas.map((a) => `<p>${mk(a)}</p>`).join("")}${lijst("Feiten en cijfers", feiten)}${lijst("Wie zegt wat", partijen)}${lijst("Wat volgt", vervolg)}
    <div class="ctx-v">Samenvatting in eigen woorden op basis van ${basis}. Lees voor citaten en details het origineel bij de bron.</div></div>`;
}
let ctxBezig = false;
async function ctxVullen() {
  if (ctxBezig) return;
  ctxBezig = true;
  try {
    const plekken = [...main.querySelectorAll(".ctxp:not([data-k])")];
    if (!plekken.length) return;
    const nodig = [...new Set(plekken.map((p) => p.dataset.url).filter((u) => !CTX.has(u)))];
    for (let i = 0; i < nodig.length; i += 100) {
      const deel = nodig.slice(i, i + 100);
      const { data } = await safe(sb.rpc("samenvattingen", { p_urls: deel }));
      deel.forEach((u) => CTX.set(u, null));
      (data || []).forEach((r) => CTX.set(r.url, r));
    }
    plekken.forEach((p) => {
      if (!p.isConnected) return;
      p.dataset.k = "1";
      const c = CTX.get(p.dataset.url);
      if (!c) return;
      const d = document.createElement("details");
      d.className = "ctx";
      d.innerHTML = ctxHtml(c);
      // Op het zoekscherm: open als de treffer alleen in de samenvatting staat
      if (ctxTermen && ctxTermen.length) {
        const item = p.closest(".item");
        const zicht = item ? item.textContent.toLowerCase() : "";
        const lang = [c.tekst, ...(c.feiten || []), ...(c.partijen || []).map((x) => `${x.naam} ${x.standpunt || ""}`)].join(" ").toLowerCase();
        if (ctxTermen.some((t) => lang.includes(t.toLowerCase()) && !zicht.includes(t.toLowerCase()))) d.open = true;
      }
      p.replaceWith(d);
    });
  } finally {
    ctxBezig = false;
    if (main.querySelector(".ctxp:not([data-k])")) setTimeout(ctxVullen, 0);
  }
}

const block = (title, rows, n, cls) => (rows ? `<div class="block${cls ? " " + cls : ""}"><div class="bh">${title}${n != null ? `<span class="badge">${n}</span>` : ""}</div>${rows}</div>` : "");

// ---------- cache (alleen in het geheugen, wordt geleegd bij uitloggen)
const CACHE_MS = 5 * 60 * 1000;
const lists = {};
let catCache = null;
let liCache = null; // volglijst LinkedIn: { t, accounts }
let labelCache = null; // eigen labels: Map naam -> 'eigen' | 'volgen'
function editionList(soort) {
  const c = lists[soort];
  if (c && Date.now() - c.t < CACHE_MS) return c.p;
  const p = (async () => {
    const r = await sb.from("editions").select("id,datum").eq("soort", soort).order("datum", { ascending: false }).limit(400);
    if (r.error) delete lists[soort];
    return r;
  })();
  lists[soort] = { t: Date.now(), p };
  return p;
}
async function eigenLabels() {
  if (labelCache) return labelCache;
  const { data } = await safe(sb.from("eigen_labels").select("naam,soort,volgorde").order("volgorde"));
  // Terugval als de tabel niet leesbaar is
  const rows = data && data.length ? data : [["Centraal Beheer", "eigen"], ["Syntrus", "eigen"], ["Attens", "eigen"], ["Argenta", "volgen"], ["Vista", "volgen"]].map(([naam, soort]) => ({ naam, soort }));
  labelCache = new Map(rows.map((r) => [r.naam, r.soort]));
  return labelCache;
}
const nameCls = (n) => ({ eigen: "pref", volgen: "hl" }[labelCache && labelCache.get(n)] || "");

// ---------- auth
let signedIn = null; // null = nog onbekend, true/false = laatst getoonde scherm
async function boot() {
  const { data } = await sb.auth.getSession();
  data.session ? showApp() : showLogin();
  // Token-verversingen en terugkeren naar de tab sturen ook events; alleen reageren op echte wissel.
  sb.auth.onAuthStateChange((_e, s) => { if (s && signedIn !== true) showApp(); else if (!s && signedIn !== false) showLogin(); });
}
function showLogin() {
  signedIn = false;
  rid++;
  Object.keys(lists).forEach((k) => delete lists[k]); catCache = null; liCache = null; labelCache = null; dosLijstCache = null;
  $("#main").innerHTML = ""; $("#sub").innerHTML = ""; $("#password").value = "";
  $("#app").hidden = true; $("#login").hidden = false;
}
let started = false;
function showApp() { signedIn = true; $("#login").hidden = true; $("#app").hidden = false; if (!started) { started = true; window.addEventListener("hashchange", route); } route(); }
// Gebruikersnaam zonder @ wordt aangevuld met het vaste domein (bijv. "Achmea" -> achmea@hypotheekmarkt.nl)
function loginEmail(v) { v = v.trim().toLowerCase(); return v.includes("@") ? v : v + "@hypotheekmarkt.nl"; }
$("#loginForm").addEventListener("submit", async (e) => {
  e.preventDefault();
  $("#loginErr").textContent = "";
  const { error } = await sb.auth.signInWithPassword({ email: loginEmail($("#email").value), password: $("#password").value });
  if (error) $("#loginErr").textContent = "Inloggen mislukt: controleer e-mailadres en wachtwoord.";
});
$("#logout").addEventListener("click", () => sb.auth.signOut());

// ---------- zoeken (altijd in de kopbalk)
function recentZoek() { $("#zoekRecent").innerHTML = pref.get("zoek", []).map((q) => `<option value="${esc(q)}">`).join(""); }
$("#zoekForm").addEventListener("submit", (e) => {
  e.preventDefault();
  const q = $("#zoekQ").value.trim();
  if (q.length < 2) return;
  pref.set("zoek", [q, ...pref.get("zoek", []).filter((x) => x !== q)].slice(0, 8));
  recentZoek();
  location.hash = "#zoek/" + encodeURIComponent(q);
});
$("#zoekKnop").addEventListener("click", () => {
  const open = !document.body.classList.contains("zoek-open");
  document.body.classList.toggle("zoek-open", open);
  $("#zoekKnop").setAttribute("aria-expanded", open);
  if (open) $("#zoekQ").focus();
});
recentZoek();

// ---------- router
let rid = 0; // groeit bij elke navigatie; trage antwoorden van een vorige pagina worden genegeerd
function route() {
  rid++;
  ctxTermen = null;
  const [v = "dag", arg, arg2] = (location.hash.slice(1) || "dag").split("/");
  document.querySelectorAll(".tabs a").forEach((a) => { const on = a.dataset.v === v; a.classList.toggle("on", on); if (on) a.setAttribute("aria-current", "page"); else a.removeAttribute("aria-current"); });
  const on = document.querySelector(".tabs a.on");
  $("#ptitel").textContent = v === "zoek" ? "Zoeken" : on ? on.textContent.trim() : "";
  if (on && on.scrollIntoView && mobiel()) on.scrollIntoView({ block: "nearest", inline: "nearest" });
  if (v !== "zoek") { document.body.classList.remove("zoek-open"); }
  if (v === "dag" || v === "week") return editionView(v, arg, arg2);
  if (v === "dossiers") return dossiersView(arg);
  if (v === "linkedin") return linkedinView();
  if (v === "archief") return archiefView();
  if (v === "rentes") return rentesView(arg);
  if (v === "grafieken") { location.replace("#rentes"); return; } // oude links
  if (v === "zoek") return zoekView(decodeURIComponent(arg || ""));
  location.hash = "#dag";
}
const main = $("#main");
let ctxTimer = null;
new MutationObserver(() => { clearTimeout(ctxTimer); ctxTimer = setTimeout(ctxVullen, 60); }).observe(main, { childList: true, subtree: true });
const loading = () => (main.innerHTML = `<div class="empty" role="status">Laden…</div>`);
const fail = (e) => (main.innerHTML = `<div class="empty" role="alert">Er ging iets mis bij het laden: ${esc(e.message || e)}</div>`);

// Deelknop: kop, zin, bron en een link naar precies dit bericht
main.addEventListener("click", async (e) => {
  const b = e.target.closest && e.target.closest(".share");
  if (b) {
    e.stopPropagation();
    const it = SHARE.get(b.dataset.id); if (!it) return;
    const url = `${location.origin}${location.pathname}#${it.soort}/${it.datum}/i${b.dataset.id}`;
    const txt = [it.kop, it.zin, safeUrl(it.bron_url) ? `Bron: ${it.bron_url}` : "", url].filter(Boolean).join("\n");
    let ok = false;
    try { await navigator.clipboard.writeText(txt); ok = true; } catch {
      const ta = document.createElement("textarea"); ta.value = txt; ta.setAttribute("readonly", ""); ta.style.position = "fixed"; ta.style.opacity = "0";
      document.body.appendChild(ta); ta.select(); try { ok = document.execCommand("copy"); } catch { ok = false; } ta.remove();
    }
    b.textContent = ok ? "Gekopieerd ✓" : "Kopiëren lukte niet";
    if (ok && history.replaceState) history.replaceState(null, "", `#${it.soort}/${it.datum}/i${b.dataset.id}`);
    setTimeout(() => (b.textContent = "Deel"), 2000);
    return;
  }
  const d = e.target.closest && e.target.closest(".item.dim");
  if (d && !e.target.closest("a")) d.classList.remove("dim");
});

// ---------- dag / week
async function editionView(soort, datum, focus) {
  const my = rid;
  loading();
  $("#kicker").textContent = soort === "week" ? "Weekoverzicht" : "Ochtendoverzicht";
  const { data: list, error } = await editionList(soort);
  if (my !== rid) return;
  if (error) return fail(error);
  if (!list.length) { main.innerHTML = `<div class="empty">Nog geen ${soort === "week" ? "weekoverzichten" : "dagoverzichten"} in de database.</div>`; $("#sub").innerHTML = ""; return; }
  const cur = list.find((x) => x.datum === datum) || list[0];
  const idx = list.indexOf(cur);
  const laatste = idx === 0;
  // Bezoek onthouden (alleen voor de nieuwste dageditie): gemiste edities en nieuwe berichten markeren
  const gezien = pref.get("gezien", null), bezoek = pref.get("bezoek", null);
  const gemist = soort === "dag" && laatste && gezien ? list.filter((x) => x.datum > gezien && x.datum < cur.datum).length : 0;
  // LinkedIn: dag = wat de run die ochtend vond; week = zelfde selectie als de weekmail (database-functie linkedin_week)
  const liQ = soort === "week"
    ? sb.rpc("linkedin_week", { p_datum: cur.datum })
    : sb.from("linkedin_posts").select("*").eq("gevonden_op", cur.datum).order("relevantie", { ascending: false }).order("post_datum", { ascending: false }).limit(12);
  const [{ data: ed, error: e1 }, { data: items, error: e2 }, { data: hist, error: e3 }, { data: li }, { data: pos }, { data: mx }, { data: bk }, { data: ver }, { data: eerder }] = await Promise.all([
    sb.from("editions").select("*").eq("id", cur.id).single(),
    sb.from("items").select("*").eq("edition_id", cur.id).order("positie"),
    sb.from("kerncijfers").select("*").lte("datum", cur.datum).order("datum", { ascending: false }).limit(31),
    safe(liQ), // fouten in de extra blokken mogen de editie niet blokkeren
    safe(sb.rpc("onze_positie", { p_datum: cur.datum })),
    safe(sb.rpc("rente_matrix", { p_datum: cur.datum, p_soort: soort })),
    safe(sb.rpc("binnenkort", { p_datum: cur.datum })),
    soort === "dag" ? safe(sb.rpc("verantwoording", { p_datum: cur.datum })) : { data: null },
    soort === "dag" ? safe(sb.rpc("eerdere_top", { p_datum: cur.datum, p_n: Math.min(Math.max(3, gemist), 5) })) : { data: null },
    eigenLabels(),
  ]);
  if (my !== rid) return;
  if (e1 || e2 || e3) return fail(e1 || e2 || e3);
  const k = hist && hist[0] && hist[0].datum === cur.datum ? hist[0] : null;
  $("#sub").innerHTML = soort === "week" ? `Week ${weekNr(ed.datum)}<span class="lang"><br>${esc(ed.periode || lang(ed.datum))}</span>` : `<span class="kort">${esc(kort(ed.datum))}</span><span class="lang">${esc(lang(ed.datum))}<br>nieuws ${esc(ed.periode || "")}</span>`;
  // Nieuw sinds het vorige bezoek: alleen tonen als een deel van de berichten nieuw is
  let nieuw = new Set();
  if (soort === "dag" && laatste && bezoek) {
    const n = items.filter((i) => i.created_at && i.created_at > bezoek);
    if (n.length && n.length < items.length) nieuw = new Set(n.map((i) => i.id));
  }
  const filt = pref.get("labels", []);
  const sel = `<div class="bar">
    <button class="btn ghost nav" id="nw" ${idx + 1 >= list.length ? "disabled" : ""} aria-label="Eerdere uitgave"><span aria-hidden="true">←</span><span class="lt"> Eerder</span></button>
    <select id="pick" aria-label="Kies uitgave">${list.map((x) => `<option value="${x.datum}" ${x.id === cur.id ? "selected" : ""}>${esc(soort === "week" ? `Week ${weekNr(x.datum)} · ${dm(x.datum)}` : lang(x.datum))}</option>`).join("")}</select>
    <button class="btn ghost nav" id="nx" ${idx === 0 ? "disabled" : ""} aria-label="Latere uitgave"><span class="lt">Later </span><span aria-hidden="true">→</span></button>
    <span class="grow"></span>
    <div class="lf" role="group" aria-label="Toon vooral berichten voor"><span class="small">Voor jou:</span>${LABELS.map((l) => `<button type="button" class="pill-btn ${l}" data-l="${l}" aria-pressed="${filt.includes(l)}">${l}</button>`).join("")}</div>
  </div>`;
  const { data: dk } = items.length ? await safe(sb.from("dossier_items").select("item_id,dossiers(slug,titel)").eq("uitgesloten", false).in("item_id", items.map((i) => i.id))) : { data: null };
  if (my !== rid) return;
  DOSK = new Map();
  (dk || []).forEach((r) => { if (!r.dossiers) return; if (!DOSK.has(r.item_id)) DOSK.set(r.item_id, []); DOSK.get(r.item_id).push(r.dossiers); });
  main.innerHTML = sel
    + `<div class="layout"><aside class="side" aria-label="Rente">${sidebar(k, hist || [], pos, mx, cur.datum, soort)}</aside><section class="mainp">${mainPanel(soort, ed, items, li || [], { bk, ver, eerder, gemist, gezien, nieuw })}</section></div>`;
  $("#pick").onchange = (e) => (location.hash = `#${soort}/${e.target.value}`);
  $("#nw").onclick = () => (location.hash = `#${soort}/${list[idx + 1].datum}`);
  $("#nx").onclick = () => (location.hash = `#${soort}/${list[idx - 1].datum}`);
  main.querySelectorAll(".lf .pill-btn").forEach((b) => (b.onclick = () => {
    const on = b.getAttribute("aria-pressed") !== "true";
    b.setAttribute("aria-pressed", on);
    pref.set("labels", [...main.querySelectorAll('.lf .pill-btn[aria-pressed="true"]')].map((x) => x.dataset.l));
    filterLabels();
  }));
  filterLabels();
  if (focus) {
    const el = document.getElementById(focus);
    if (el) { el.classList.remove("dim"); el.classList.add("flash"); el.scrollIntoView({ block: "center" }); }
  }
  if (soort === "dag" && laatste) { pref.set("gezien", cur.datum); pref.set("bezoek", new Date().toISOString()); }
}

// Berichten zonder een gekozen label klappen in tot één regel (klik om open te klappen)
function filterLabels() {
  const f = pref.get("labels", []);
  main.querySelectorAll(".item[data-l]").forEach((el) => {
    const ls = el.dataset.l.split(" ");
    el.classList.toggle("dim", f.length > 0 && !ls.some((l) => f.includes(l)));
  });
}

// Rentewijzigingen in één regel; het hele stuk staat op het tabblad Rentes
function renteLink(mx, datum, soort) {
  const m = matrix(mx);
  const wat = m ? `<b>${m.n} verstrekker${m.n === 1 ? "" : "s"}</b>${m.n ? `: ${m.samen}` : " gewijzigd"}<span class="small"> · t.o.v. ${esc(dm(mx.van))}</span>` : `<span class="small">Nog geen tariefmetingen voor deze datum.</span>`;
  return `<a class="rlink" href="#rentes/${esc(datum)}"><span class="rl-t">${soort === "week" ? "Rente deze week" : "Rentewijzigingen"}</span><span class="rl-w">${wat}</span><span class="rl-n">Peloton, wijzigingen en grafieken →</span></a>`;
}

function sidebar(k, hist, pos, mx, datum, soort) {
  const rl = renteLink(mx, datum, soort);
  if (!k) return `<div class="sh">Rente</div>${rl}<div class="small">Geen kerncijfers voor deze dag.</div>`;
  const p = hist.find((r) => r.datum <= iso(new Date(dObj(k.datum).getTime() - 7 * 864e5)));
  const rD = p && p.rente10_ltv100 != null && k.rente10_ltv100 != null ? bp(k.rente10_ltv100 - p.rente10_ltv100) : null;
  const sD = p && p.swap10 != null && k.swap10 != null ? bp(k.swap10 - p.swap10) : null;
  const marge = k.marge_bp;
  const mD = p && p.marge_bp != null && marge != null ? marge - p.marge_bp : null;
  // Marge tegen de eigen bandbreedte van de afgelopen 30 noteringen, niet tegen een vaste norm
  const band = hist.slice(0, 30).map((r) => r.marge_bp).filter((x) => x != null);
  const bMin = band.length ? Math.min(...band) : null, bMax = band.length ? Math.max(...band) : null;
  let mX = "", mWarn = false;
  if (marge != null && band.length >= 5) {
    const plek = marge <= bMin ? "laagste" : marge >= bMax ? "hoogste" : marge - bMin <= (bMax - bMin) / 4 ? "onderste kwart" : marge - bMin >= (3 * (bMax - bMin)) / 4 ? "bovenste kwart" : "midden";
    mWarn = plek === "laagste" || plek === "hoogste";
    mX = `30 noteringen ${bMin}–${bMax} bp · ${plek === "laagste" || plek === "hoogste" ? `<b>${plek} in 30</b>` : plek}`;
  }
  const kpi = (t, v, d, x, warn, tip) => `<div class="kpi"${tip ? ` title="${esc(tip)}"` : ""}><div class="t">${t}</div><div class="v">${v}</div><div class="d">${d}</div>${x ? `<div class="x${warn ? " warn-x" : ""}">${x}</div>` : ""}</div>`;
  const t5 = (title, list) => {
    list = (list || []).slice(0, 5);
    const spr = list.length > 1 ? bp(list[list.length - 1][1] - list[0][1]) : 0;
    const rows = list.map(([n, v], i) => `<tr><td class="n">${i + 1}</td><td class="${nameCls(n)}">${esc(n)}</td><td class="r">${pc(v)}%</td></tr>`).join("");
    return `<h4>${title}</h4><table>${rows}<tr class="sp"><td colspan="3">Gemiddelde 1–5: <b>${pc(list.reduce((t, x) => t + +x[1], 0) / (list.length || 1))}%</b> · spreiding <b>${spr} bp</b></td></tr></table>`;
  };
  // Duiding in één regel: wat swap en rente deden en wat dat voor de marge betekent
  let duid = "";
  if (sD != null && rD != null && mD != null) {
    const oordeel = mD <= -5 ? "marge onder druk" : mD >= 5 ? "marge verruimt" : "marge stabiel";
    duid = `<div class="duid${mD <= -5 ? " neg" : mD >= 5 ? " pos" : ""}"><b>Week:</b> swap ${sg(sD)}, rente ${sg(rD)} bp → <b>${oordeel}</b> (${sg(mD)} bp)</div>`;
  }
  const kline = `Rente ${pc(k.rente10_ltv100)}%${rD ? ` <span class="${rD < 0 ? "down" : "up"}">${rD < 0 ? "▼" : "▲"}${Math.abs(rD)}</span>` : ""} · Swap ${pc(k.swap10)}%${sD ? ` <span class="${sD < 0 ? "down" : "up"}">${sD < 0 ? "▼" : "▲"}${Math.abs(sD)}</span>` : ""} · Marge ${marge ?? "n.b."} bp`;
  let h = `<div class="sh hide-m">Rente</div>${duid}${rl}<details class="more"${smal() ? "" : " open"}><summary><span class="kline">${kline}</span><span class="sr"> Toon kerncijfers, positie en top 5</span></summary><div class="kpis">`
    + kpi("Hypotheekrente 10j (100% LTV)", pc(k.rente10_ltv100) + "%", dl(rD), "gem. 5 laagste tarieven", false, `Gemiddelde van de 5 laagste tarieven 10 jaar vast bij 100% LTV (Moneywise, stand ${dm(k.rente_peil)}).`)
    + kpi("Swaprente 10j", pc(k.swap10) + "%", dl(sD), "", false, `10-jaars euroswap, slot ${dm(k.swap_slot)} (BlueGamma).`)
    + kpi("Rentemarge", marge != null ? marge + " bp" : "n.b.", dl(mD), mX, mWarn, "Hypotheekrente min swaprente. De band is het laagste en hoogste niveau van de laatste 30 noteringen.")
    + `</div>` + positie(pos)
    + `<div class="sh">Top 5 laagste tarieven · 10j</div><div class="t5">${t5("Met NHG", k.top5_nhg)}${t5("100% LTV", k.top5_ltv)}</div>`;
  const c = k.curve;
  if (c && c.nu) {
    const cell = (a, i) => (a ? pc(a[i]) : "n.b.");
    const st = (a) => (a ? bp(a[2] - a[0]) + " bp" : "n.b.");
    h += `<div class="sh">Rentecurve NHG</div><div class="curve"><table><tr><th></th><th>nu</th><th>week</th><th>maand</th></tr>`
      + ["5j", "10j", "20j"].map((j, i) => `<tr><td>${j}</td><td>${cell(c.nu, i)}</td><td>${cell(c.week, i)}</td><td>${cell(c.maand, i)}</td></tr>`).join("")
      + `<tr class="st"><td>steil</td><td>${st(c.nu)}</td><td>${st(c.week)}</td><td>${st(c.maand)}</td></tr></table></div>`;
  }
  h += `<details class="uitleg"><summary>Hoe berekend?</summary><div class="small">Rente: gemiddelde van de 5 laagste tarieven 10 jaar vast bij 100% LTV (Moneywise, ${dm(k.rente_peil)}). Swap: slot ${dm(k.swap_slot)} (BlueGamma). Marge: rente − swap, vergeleken met de laagste en hoogste marge van de laatste 30 noteringen. Positie: plek van het laagste reguliere tarief per aanbieder op Moneywise, zonder groene producten. Top 5: laagste reguliere tarief per aanbieder. Rentecurve: gemiddelde van de 5 laagste NHG-tarieven per looptijd; steilheid = 20j min 5j${c && c.peil ? ` (peildata nu ${dm(c.peil)}, week ${dm(c.week_peil)}, maand ${dm(c.maand_peil)})` : ""}. Groen = eigen labels, blauw = gevolgd.${k.bronnoot ? " " + esc(k.bronnoot) : ""}</div></details></details>`;
  return h;
}

// Positie van de eigen en gevolgde labels per scenario: plek (tarief, afstand tot #1)
function positie(pos) {
  const rows = (pos && pos.rijen) || [];
  if (!rows.length) return "";
  const by = new Map();
  rows.forEach((r) => { if (!by.has(r.naam)) by.set(r.naam, { naam: r.naam, soort: r.soort, c: {} }); by.get(r.naam).c[r.pagina] = r; });
  const cel = (r) => {
    if (!r) return `<td class="na" title="Niet in de lijst">–</td>`;
    const tip = `${r.naam} ${PAG[r.pagina]}: ${pc(r.tarief)}% · plek ${r.rang} van ${r.van} · ${r.tot1} bp boven #1, ${r.tot5 > 0 ? r.tot5 + " bp boven #5" : "in de top 5"}${r.stap ? ` · stap ${sg(r.stap)} bp` : ""}`;
    return `<td class="${r.rang <= 5 ? "in5" : ""}" title="${esc(tip)}"><b>${r.rang}${r.stap ? `<i class="${r.stap < 0 ? "down" : "up"}" aria-hidden="true">${r.stap < 0 ? "▼" : "▲"}</i>` : ""}</b><span>+${r.tot1}</span></td>`;
  };
  let lastSoort = null;
  const body = [...by.values()].map((x) => {
    const sep = lastSoort && x.soort !== lastSoort ? " sep" : ""; lastSoort = x.soort;
    return `<tr class="${x.soort}${sep}"><th scope="row">${esc(x.naam)}</th>${PAGS.map((p) => cel(x.c[p])).join("")}</tr>`;
  }).join("");
  return `<div class="sh">Positie op Moneywise${pos.datum ? ` · ${dm(pos.datum)}` : ""}</div><table class="pos"><tr><th></th><th>NHG<br>5j</th><th>NHG<br>10j</th><th>NHG<br>20j</th><th>100%<br>10j</th></tr>${body}</table>
    <div class="small">Plek in de ranglijst en afstand tot #1 in bp. Vetgedrukt groen = top 5; ▼▲ = stap sinds de vorige stand.</div>`;
}

function groupBy(arr, key) {
  const m = new Map();
  arr.forEach((x) => { const g = x[key] || ""; if (!m.has(g)) m.set(g, []); m.get(g).push(x); });
  return [...m.entries()];
}

// Rentewijzigingen als matrix: verstrekker × scenario, stap in bp
function matrix(mx) {
  const rows = (mx && mx.rijen) || [];
  if (!rows.length) return null;
  const by = new Map();
  rows.forEach((r) => { if (!by.has(r.naam)) by.set(r.naam, { naam: r.naam, soort: r.soort, c: {} }); by.get(r.naam).c[r.pagina] = r; });
  const all = [...by.values()];
  const steps = (x) => PAGS.map((p) => x.c[p] && x.c[p].stap).filter((s) => s);
  const moved = all.filter((x) => steps(x).length);
  const still = all.filter((x) => x.soort && !steps(x).length);
  const minS = (x) => Math.min(...steps(x));
  moved.sort((a, b) => (b.soort ? 1 : 0) - (a.soort ? 1 : 0) || minS(a) - minS(b) || a.naam.localeCompare(b.naam));
  const alle = moved.flatMap(steps);
  const neer = moved.filter((x) => steps(x).some((s) => s < 0)).length, op = moved.filter((x) => steps(x).some((s) => s > 0)).length;
  const gem = alle.length ? Math.round(alle.reduce((t, s) => t + s, 0) / alle.length) : 0;
  const samen = moved.length
    ? `${neer ? `${neer} verlaagd` : ""}${neer && op ? ", " : ""}${op ? `${op} verhoogd` : ""} · gemiddeld ${sg(gem)} bp`
    : "geen wijzigingen";
  const cell = (x, p) => { const r = x.c[p]; if (!r) return `<td class="na">–</td>`; return `<td title="${esc(`${x.naam} ${PAG[p]}: ${pc(r.tarief)}%`)}">${r.stap ? stapHtml(r.stap) : `<span class="flat">·</span>`}</td>`; };
  const tr = (x, cls) => `<tr class="${x.soort || ""}${cls ? " " + cls : ""}"><th scope="row" class="${nameCls(x.naam)}">${esc(x.naam)}</th>${PAGS.map((p) => cell(x, p)).join("")}</tr>`;
  const body = moved.map((x) => tr(x)).join("") + (still.length ? `<tr class="kop"><td colspan="5">Eigen en gevolgde labels zonder wijziging</td></tr>` + still.map((x) => tr(x, "still")).join("") : "");
  return { n: moved.length, samen, kop: `<b>${moved.length} verstrekker${moved.length === 1 ? "" : "s"}</b>: ${samen}<span class="small"> · t.o.v. ${dm(mx.van)}</span>`, tabel: `<table class="mtx"><tr><th></th>${PAGS.map((p) => `<th>${PAG[p].replace(" ", "<br>")}</th>`).join("")}</tr>${body}</table>
    <div class="small">Stap in basispunten in het laagste reguliere tarief per verstrekker (Moneywise), stand ${dm(mx.tot)} tegen ${dm(mx.van)}.</div>` };
}

function mainPanel(soort, ed, items, li, x) {
  SHARE.clear();
  const reg = (i) => { SHARE.set(String(i.id), { kop: i.kop, zin: i.zin, bron_url: i.bron_url, soort, datum: ed.datum }); return i.id; };
  const nw = (i) => (x.nieuw && x.nieuw.has(i.id) ? `<span class="nieuw">nieuw</span> ` : "");
  const datumMeta = (i) => (i.nieuws_datum && (soort === "week" || i.nieuws_datum !== ed.datum) ? esc(kort(i.nieuws_datum)) : "");
  const by = (s) => items.filter((i) => i.sectie === s);
  const top = by("top"), nws = by("nieuws"), toez = by("toezicht"), bed = by("bedrijf");
  const dui = ed.duiding || [];
  const out = [];
  if (x.gemist > 0) out.push(`<div class="gemist" role="status">Je hebt ${x.gemist === 1 ? "1 editie" : `${x.gemist} edities`} gemist sinds je laatste bezoek (${esc(kort(x.gezien))}). De belangrijkste berichten staan onder <a href="#eerder">Eerder</a>.</div>`);
  // Binnenkort: komende data uit de agenda
  const bk = x.bk || [];
  if (bk.length) out.push(`<details class="binnen"><summary><b>Binnenkort</b> ${bk.map((b) => `<span class="bk">${esc(dm(b.datum))} ${esc(b.instantie || (b.tekst || "").split(" ").slice(0, 3).join(" "))}</span>`).join("")}</summary>${bk.map((b) => `<div class="bki"><b>${esc(kort(b.datum))}</b> ${b.instantie ? `<span class="small">${esc(b.instantie)}</span> ` : ""}${esc(b.tekst)}</div>`).join("")}</details>`);
  const duiBlk = block(soort === "week" ? "Weekduiding" : "Duiding van de week", dui.map((d) => item({ text: d.tekst, m: meta(pills(d.labels)), labels: d.labels })).join(""), dui.length || null);
  if (soort === "week") out.push(duiBlk);
  out.push(block(soort === "week" ? "Top 5 van de week" : "Belangrijkst vandaag",
    top.map((t, i) => item({ id: reg(t), labels: t.labels, head: `<span class="num">${i + 1}</span>${nw(t)}${esc(t.kop)}`, text: t.zin, sub: t.waarom ? `<b>Waarom relevant:</b> ${esc(t.waarom)}` : "", m: meta(pills(t.labels), datumMeta(t), src(t.bron_naam, t.bron_url)) })).join("") || item({ text: "Geen nieuws van betekenis in deze periode." }), top.length));
  const wt = ed.watch || [];
  out.push(block("Watchlist", wt.map((w) => item({ lead: esc(w.naam) + arrow(w.richting, w.per), text: w.tekst, m: meta(w.bron ? src(w.bron[0], w.bron[1]) : "") })).join(""), wt.length));
  out.push(block("Bedrijven in beeld", bed.map((b) => item({ id: reg(b), labels: b.labels, head: b.kop ? nw(b) + esc(b.kop) : "", lead: b.kop ? "" : nw(b) + esc(b.categorie), text: b.zin, m: meta(b.kop ? esc(b.categorie) : "", pills(b.labels), datumMeta(b), src(b.bron_naam, b.bron_url)) })).join(""), bed.length));
  if (li.length) out.push(block(soort === "week" ? "LinkedIn deze week" : "Nieuw op LinkedIn", li.map((p) => liItem(p)).join("") + `<div class="item small"><a href="#linkedin">Alle LinkedIn-posts en de volglijst →</a></div>`, li.length));
  out.push(block("Nieuws per categorie", groupBy(nws, "categorie").map(([c, its]) => `<div class="sg">${esc(c)}</div>` + its.map((i) => item({ id: reg(i), labels: i.labels, head: i.kop ? nw(i) + esc(i.kop) : "", lead: i.kop ? "" : nw(i), text: i.zin, m: meta(pills(i.labels), datumMeta(i), src(i.bron_naam, i.bron_url)) })).join("")).join(""), nws.length));
  let tr = groupBy(toez, "categorie").map(([c, its]) => `<div class="sg">${esc(c)}</div>` + its.map((i) => item({ id: reg(i), labels: i.labels, head: i.kop ? nw(i) + esc(i.kop) : "", lead: i.kop ? "" : nw(i), text: i.zin, sub: i.impact ? `<b>Impact:</b> ${esc(i.impact)}` : "", m: meta(pills(i.labels), datumMeta(i), src(i.bron_naam, i.bron_url)) })).join("")).join("");
  const ag = ed.agenda || [];
  if (ag.length) tr += `<div class="sg">Komende data</div>` + ag.map((a) => item({ lead: `${esc(a.datum)} · ${esc(a.instantie)}`, text: a.tekst, m: meta(pills(a.labels)), labels: a.labels })).join("");
  if (!tr && soort === "week") tr = item({ text: "Geen relevante toezicht- of beleidsberichten in deze periode." });
  out.push(block("Toezicht &amp; beleid", tr, toez.length || null));
  const vb = ed.vooruitblik || [];
  out.push(block("Vooruitblik volgende week", vb.map((v) => item({ lead: esc(v.datum), text: v.tekst, m: meta(pills(v.labels)), labels: v.labels })).join(""), vb.length));
  // Eerder: topberichten van de vorige dagedities
  const er = x.eerder || [];
  if (er.length) {
    const rows = groupBy(er, "datum").map(([d, its]) => `<div class="sg"><a href="#dag/${esc(d)}">${esc(lang(d))}</a></div>` + its.map((i) => `<div class="item compact" ${i.labels && i.labels.length ? `data-l="${esc(i.labels.join(" "))}"` : ""}><a href="#dag/${esc(d)}/i${esc(i.id)}">${esc(i.kop || i.zin)}</a></div>`).join("")).join("");
    out.push(`<details class="block eerder" id="eerder"${x.gemist > 0 ? " open" : ""}><summary class="bh">Eerder<span class="badge">${er.length}</span></summary>${rows}</details>`);
  }
  // Verantwoording: één regel; de productienotities van de run staan ingeklapt
  const v = x.ver;
  const vr = v && v.beoordeeld != null ? `<div class="ver">${v.beoordeeld ? `${v.beoordeeld} feedberichten uit ${v.bronnen} bronnen beoordeeld, ` : ""}${v.opgenomen} opgenomen${v.bijgewerkt ? ` · bijgewerkt ${new Date(v.bijgewerkt).toLocaleTimeString("nl-NL", { timeZone: "Europe/Amsterdam", hour: "2-digit", minute: "2-digit" })}` : ""}</div>` : "";
  const notes = [ed.niet_gevonden ? `<b>Niet gevonden of achter betaalmuur:</b> ${esc(ed.niet_gevonden)}` : "", ed.basis ? `<b>Basis:</b> ${esc(ed.basis)}` : ""].filter(Boolean).join("<br>");
  out.push(`<div class="foot">${vr}Samengesteld door Claude op basis van openbare bronnen. Labels: ${pills(["Hypo"])} hypotheekexpert · ${pills(["Digi"])} digitalisering · ${pills(["Board"])} directie.${notes ? `<details class="uitleg"><summary>Bronnen en beperkingen</summary>${notes}</details>` : ""}</div>`);
  return out.join("");
}

// ---------- Peloton: alle aanbieders van één scenario als stippen op een tariefas (sinds 7-12-2026)
// Data: database-functie peloton(datum, pagina, terug). De stippen schuiven van de stand "terug" dagen eerder
// naar de stand van nu. Eigen labels groen, gevolgde blauw, de rest grijs; de kopgroep (top 5) is gearceerd.
const TZ = { timeZone: "Europe/Amsterdam" };
const tijd = (ts) => new Date(ts).toLocaleTimeString("nl-NL", { ...TZ, hour: "2-digit", minute: "2-digit" });
const dagVan = (ts) => new Date(ts).toLocaleDateString("sv-SE", TZ);
const tijdDag = (ts) => `${kort(dagVan(ts))} ${tijd(ts)}`;
const TERUG = { 1: "de vorige dag", 7: "een week eerder", 30: "30 dagen eerder" };
const rustig = () => window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
let PEL = null; // { p, datum } van het getoonde peloton, voor opnieuw tekenen bij een andere breedte

function pelotonKader(p, terug) {
  return `<section class="pel" id="pel" aria-label="Peloton">
    <div class="pel-kop">
      <div class="pel-t"><b>Peloton</b> <span class="small">laagste reguliere tarief per aanbieder op Moneywise</span></div>
      <label class="small pel-cmp">vergelijk met <select id="pelTerug">${[1, 7, 30].map((n) => `<option value="${n}"${n === terug ? " selected" : ""}>${TERUG[n]}</option>`).join("")}</select></label>
      <button type="button" class="btn ghost pel-play" id="pelPlay" aria-label="Speel de beweging opnieuw af">▶ Afspelen</button>
    </div>
    <div id="pelBody">${pelotonBody(p, terug)}</div>
  </section>`;
}

function pelotonBody(p, terug) {
  const rij = (p && p.rijen) || [];
  if (!rij.length) return `<div class="small" style="padding:20px 0">Nog geen tarieven voor dit scenario op deze datum.</div>`;
  const lab = rij.filter((r) => r.label).sort((a, b) => (a.label === b.label ? a.rang - b.rang : a.label === "eigen" ? -1 : 1));
  const regel = (r) => {
    const naar5 = r.tot5 > 0 ? `${r.tot5} bp naar plek 5` : "in de kopgroep";
    let beweeg = "";
    if (r.oud_rang != null) {
      const d = r.oud_rang - r.rang;
      beweeg = d > 0 ? `<span class="down">▲ ${d} ${d === 1 ? "plek" : "plekken"}</span>` : d < 0 ? `<span class="up">▼ ${-d} ${d === -1 ? "plek" : "plekken"}</span>` : `<span class="flat">zelfde plek</span>`;
      const bp = Math.round((r.tarief - r.oud) * 100);
      if (bp) beweeg += ` <span class="small">(${sg(bp)} bp)</span>`;
    } else if (r.nieuw) beweeg = `<span class="nieuw">nieuw</span>`;
    return `<div class="pr ${r.label}"><b>${esc(r.naam)}</b> ${pc(r.tarief)}% · plek <b>${r.rang}</b> van ${r.van}<br><span class="small">${naar5} · ${r.tot1} bp boven #1</span> ${beweeg}</div>`;
  };
  const kop = rij.filter((r) => r.rang <= 5).map((r) => `${esc(r.naam)} ${pc(r.tarief)}`).join(" · ");
  const laatst = p.laatste && p.laatste.fout && p.laatste.at > p.moment
    ? `<div class="pel-let">Laatste meting (${esc(tijdDag(p.laatste.at))}) mislukte: ${esc(p.laatste.fout)}. Je ziet de meting van ${esc(tijdDag(p.moment))}.</div>` : "";
  return `${laatst}<div class="pel-svg" id="pelSvg"></div>
    <div class="pel-info small" id="pelInfo" aria-live="polite">Tik of klik op een stip voor de details.</div>
    <div class="pel-eigen">${lab.map(regel).join("")}</div>
    <div class="small pel-noot"><b>Kopgroep:</b> ${kop}<br>
      Moneywise, ${p.aanbieders} aanbieders · stand ${esc(dm(p.stand))} · gemeten ${esc(tijdDag(p.moment))}${p.vergelijk ? ` · vergeleken met ${esc(tijdDag(p.vergelijk))} (${TERUG[terug] || ""})` : " · nog geen eerdere meting om mee te vergelijken"}.
      Moneywise toont niet de hele markt; groene en energielabelproducten tellen niet mee.</div>`;
}

// Stippen zonder overlap: per stip de eerste vrije laag (0, -1, +1, -2, +2 ...) binnen 11 px
function zwerm(xs, D) {
  const lagen = [0, -1, 1, -2, 2, -3, 3, -4, 4], gezet = [];
  return xs.map((x) => {
    let laag = lagen.find((l) => !gezet.some((g) => g.l === l && Math.abs(g.x - x) < 11)) ?? 0;
    gezet.push({ x, l: laag });
    return laag * D;
  });
}
// Labels in één rij uit elkaar schuiven (doel = x van de stip)
function spreid(items, L, R) {
  const s = [...items].sort((a, b) => a.x - b.x);
  for (let i = 0; i < s.length; i++) {
    s[i].lx = Math.max(s[i].x, L + s[i].w / 2);
    if (i) s[i].lx = Math.max(s[i].lx, s[i - 1].lx + s[i - 1].w / 2 + s[i].w / 2 + 6);
  }
  for (let i = s.length - 1; i >= 0; i--) {
    const max = i === s.length - 1 ? R - s[i].w / 2 : s[i + 1].lx - s[i + 1].w / 2 - s[i].w / 2 - 6;
    s[i].lx = Math.min(s[i].lx, max);
  }
  return s;
}

function pelotonTeken(p, animeer) {
  const box = document.getElementById("pelSvg");
  if (!box || !p || !p.rijen || !p.rijen.length || !box.offsetParent) return;
  const rij = p.rijen;
  const W = Math.max(320, Math.round(box.clientWidth || 640)), mob = W < 560;
  const H = mob ? 200 : 186, L = 10, R = W - 10, MID = mob ? 108 : 100, D = 11;
  const waarden = rij.flatMap((r) => [+r.tarief, r.oud != null ? +r.oud : null]).filter((v) => v != null);
  let lo = Math.min(...waarden), hi = Math.max(...waarden);
  const pad = Math.max(0.02, (hi - lo) * 0.05); lo -= pad; hi += pad;
  const X = (v) => L + ((v - lo) / (hi - lo)) * (R - L);
  const stap = [5, 10, 20, 25, 50].find((x) => ((R - L) * x) / ((hi - lo) * 100) >= 52) || 50; // minstens 52 px per streep
  let g = "";
  const [k1, k5] = p.kop || [];
  if (k1 != null && k5 != null) g += `<rect class="pk" x="${X(k1) - 9}" y="30" width="${X(k5) - X(k1) + 18}" height="${H - 56}" rx="8"/><text class="pkt" x="${X(k1) - 4}" y="43">kopgroep</text>`;
  for (let b = Math.ceil((lo * 100) / stap) * stap; b <= hi * 100; b += stap) {
    const x = X(b / 100);
    g += `<line class="pg" x1="${x}" x2="${x}" y1="30" y2="${H - 24}"/><text class="pt" x="${x}" y="${H - 8}">${pc(b / 100)}%</text>`;
  }
  // posities nu en toen (stippen in volgorde van tarief, zodat de zwerm netjes stapelt)
  const nuX = rij.map((r) => X(+r.tarief));
  const nuY = zwerm(nuX, D).map((y) => MID + y);
  const oudIdx = rij.map((r, i) => i).filter((i) => rij[i].oud != null).sort((a, b) => rij[a].oud - rij[b].oud);
  const oudY = new Array(rij.length).fill(null);
  zwerm(oudIdx.map((i) => X(+rij[i].oud)), D).forEach((y, k) => (oudY[oudIdx[k]] = MID + y));
  const cls = (r) => (r.label || "") + (r.nieuw ? " nw" : "");
  const tip = (r) => `${r.naam}: ${pc(r.tarief)}% · plek ${r.rang} van ${r.van}${r.oud != null ? ` · eerder ${pc(r.oud)}% (plek ${r.oud_rang})` : ""}`;
  // spookstip en stippellijn voor eigen en gevolgde labels die bewogen
  let spoor = "";
  rij.forEach((r, i) => {
    if (r.label && r.oud != null && Math.abs(r.oud - r.tarief) > 0.001) {
      spoor += `<line class="psp ${r.label}" x1="${X(+r.oud)}" y1="${oudY[i]}" x2="${nuX[i]}" y2="${nuY[i]}"/><circle class="pgh ${r.label}" cx="${X(+r.oud)}" cy="${oudY[i]}" r="5"/>`;
    }
  });
  const dots = rij.map((r, i) => `<g class="pd ${cls(r)}" data-i="${i}" style="transform:translate(${nuX[i]}px,${nuY[i]}px)"><title>${esc(tip(r))}</title><circle r="${r.label === "eigen" ? 7.5 : r.label === "volgen" ? 6.5 : 5}"/></g>`).join("");
  // labels: eigen boven, gevolgd onder
  const lbl = (soort, ly) => spreid(rij.map((r, i) => ({ r, i, x: nuX[i], w: (r.naam.length + 4) * 6.6 })).filter((o) => o.r.label === soort), L, R)
    .map((o) => `<line x1="${o.x}" y1="${nuY[o.i] + (ly < MID ? -8 : 8)}" x2="${o.lx}" y2="${ly + (ly < MID ? 4 : -12)}"/><text class="${soort}" x="${o.lx}" y="${ly}" text-anchor="middle">${esc(o.r.naam)} <tspan class="prg">${o.r.rang}</tspan></text>`).join("");
  const labels = `<g class="plbl">${lbl("eigen", 18)}${lbl("volgen", H - 30)}</g>`;
  box.innerHTML = `<svg viewBox="0 0 ${W} ${H}" role="img" aria-label="Peloton: ${rij.length} aanbieders op een tariefas; eigen labels groen, gevolgde blauw">${g}<g class="pspoor">${spoor}</g>${dots}${labels}</svg>`;
  const pel = document.getElementById("pel");
  const gs = box.querySelectorAll(".pd");
  const kanAnimeren = animeer && !rustig() && oudIdx.length;
  pel.classList.toggle("klaar", !kanAnimeren);
  if (!kanAnimeren) return;
  pel.classList.add("stil");
  gs.forEach((el, i) => {
    const r = rij[i];
    el.style.transform = r.oud != null ? `translate(${X(+r.oud)}px,${oudY[i]}px)` : `translate(${nuX[i]}px,${nuY[i]}px) scale(0)`;
  });
  box.getBoundingClientRect(); // stand "toen" vastleggen voordat de overgang begint
  requestAnimationFrame(() => {
    pel.classList.remove("stil");
    gs.forEach((el, i) => (el.style.transform = `translate(${nuX[i]}px,${nuY[i]}px)`));
    setTimeout(() => pel.classList.add("klaar"), 1250);
  });
}

// onPag wordt aangeroepen als het scenario verandert (de rest van het tabblad Rentes volgt)
function pelotonStart(p, datum, my, onPag) {
  PEL = { p, datum };
  const pel = document.getElementById("pel");
  if (!pel) return;
  pelotonTeken(PEL.p, true);
  const knoppen = main.querySelectorAll(".seg [data-pag]");
  const laad = async (anim) => {
    const pag = pref.get("pelPagina", "nhg_10"), terug = pref.get("pelTerug", 7);
    knoppen.forEach((b) => b.setAttribute("aria-pressed", b.dataset.pag === pag));
    $("#pelBody").style.opacity = ".5";
    const { data: np } = await safe(sb.rpc("peloton", { p_datum: datum, p_pagina: pag, p_terug: terug }));
    if (my !== rid) return;
    PEL = { p: np, datum };
    $("#pelBody").style.opacity = "";
    $("#pelBody").innerHTML = pelotonBody(np, terug);
    pelotonTeken(np, anim);
  };
  knoppen.forEach((b) => (b.onclick = () => { pref.set("pelPagina", b.dataset.pag); laad(true); if (onPag) onPag(b.dataset.pag); }));
  $("#pelTerug").onchange = (e) => { pref.set("pelTerug", +e.target.value); laad(true); };
  $("#pelPlay").onclick = () => pelotonTeken(PEL.p, true);
  pel.addEventListener("click", (e) => {
    const d = e.target.closest && e.target.closest(".pd");
    if (!d || !PEL.p) return;
    const r = PEL.p.rijen[+d.dataset.i];
    pel.querySelectorAll(".pd.sel").forEach((x) => x.classList.remove("sel"));
    d.classList.add("sel");
    $("#pelInfo").innerHTML = `<b>${esc(r.naam)}</b> ${pc(r.tarief)}%${r.product ? ` (${esc(r.product)})` : ""} · plek ${r.rang} van ${r.van} · ${r.tot1} bp boven #1`
      + (r.oud != null ? ` · eerder ${pc(r.oud)}% (plek ${r.oud_rang})` : r.nieuw ? " · nieuw in de lijst" : "")
      + ` · dit tarief sinds ${esc(tijdDag(r.sinds))}`;
  });
}
let pelResize = null;
window.addEventListener("resize", () => { clearTimeout(pelResize); pelResize = setTimeout(() => PEL && pelotonTeken(PEL.p, false), 200); });

// ---------- Wie beweegt eerst: tariefstappen per aanbieder per dag (golvenkaart)
// Data: tarief_golven(tot, dagen, pagina). Een cel is de stap tussen twee metingen, toegekend aan de dag waarop
// Moneywise hem voor het eerst toonde. Rijen staan op volgorde van de eerste stap: voorlopers boven.
const niveau = (bp) => { const a = Math.abs(bp); return a <= 3 ? 1 : a <= 6 ? 2 : a <= 10 ? 3 : 4; };
function golvenHtml(g, opts = {}) {
  if (!g || !g.rijen || !g.rijen.length || !g.dagen || !g.dagen.length) return "";
  const dagen = g.dagen;
  const sw = new Map((g.swap || []).map((s) => [s.datum, s]));
  const actief = g.rijen.filter((r) => r.stappen.length), stil = g.rijen.filter((r) => !r.stappen.length);
  const rijen = opts.compact ? actief.concat(stil.filter((r) => r.label)) : g.rijen;
  const rest = opts.compact ? stil.filter((r) => !r.label) : [];
  const omschr = (r, s) => `${r.naam}: ${s.soort === "wijziging" ? `${sg(s.bp)} bp naar ${pc(s.tarief)}%${s.product ? " (ander product)" : ""}`
    : s.soort === "nieuw" ? `nieuw in de lijst, ${pc(s.tarief)}%` : s.soort === "weg" ? "niet meer in de lijst" : `terug in de lijst, ${pc(s.tarief)}%`}`
    + ` · gezien ${tijdDag(s.om)}${s.van ? `, vorige meting ${tijdDag(s.van)}` : ""}${s.onzeker ? " (de stap kan op elk moment daartussen zijn gezet)" : ""}`;
  const cel = (r, d) => {
    const st = r.stappen.filter((s) => s.dag === d);
    if (!st.length) return `<td></td>`;
    const bp = st.reduce((t, s) => t + (s.bp || 0), 0);
    const ander = st.find((s) => s.soort !== "wijziging");
    const klasse = bp < 0 ? "d" + niveau(bp) : bp > 0 ? "u" + niveau(bp) : "n";
    const tekst = bp ? sg(bp) : ander ? { nieuw: "nieuw", weg: "weg", terug: "terug" }[ander.soort] : "±0";
    return `<td class="${klasse}${st.some((s) => s.onzeker) ? " onz" : ""}" tabindex="0" data-tip="${esc(st.map((s) => omschr(r, s)).join(" | "))}">${tekst}${st.some((s) => s.product) ? "<sup>*</sup>" : ""}</td>`;
  };
  const dagKop = (d) => {
    const golf = d.omlaag + d.omhoog >= 4;
    return `<th scope="col" class="${golf ? "golf" : ""}" title="${d.omlaag} omlaag, ${d.omhoog} omhoog · ${d.metingen} ${d.metingen === 1 ? "meting" : "metingen"}">${DAGK[(dObj(d.dag).getDay() + 6) % 7]}<br>${dm(d.dag)}${golf ? `<i>${d.omlaag ? `<span class="down">${d.omlaag}▼</span>` : ""}${d.omhoog ? `<span class="up">${d.omhoog}▲</span>` : ""}</i>` : ""}</th>`;
  };
  const swRij = dagen.map((d) => { const s = sw.get(d.dag); return s && s.stap != null ? `<td class="${s.stap < 0 ? "down" : s.stap > 0 ? "up" : "flat"}" title="Swap 10j slot ${dm(d.dag)}: ${pc(s.swap)}%">${sg(s.stap)}</td>` : `<td></td>`; }).join("");
  const swAlle = (g.swap || []).filter((s) => s.stap != null && s.datum >= dagen[0].dag && s.datum <= dagen[dagen.length - 1].dag);
  const swTot = swAlle.length ? swAlle.reduce((t, s) => t + s.stap, 0) : null;
  const body = rijen.map((r) => `<tr class="${r.label || ""}"><th scope="row">${esc(r.naam)}</th>${dagen.map((d) => cel(r, d.dag)).join("")}<td class="tot">${r.totaal ? sg(r.totaal) : r.stappen.length ? "" : "–"}</td></tr>`).join("");
  return `<div class="gk-wrap"><table class="gk"><thead><tr><th></th>${dagen.map(dagKop).join("")}<th scope="col">Totaal<br>bp</th></tr>
      <tr class="gsw"><th scope="row" title="Verandering van de 10-jaars swap (slotkoers van die handelsdag), in bp">Swap 10j</th>${swRij}<td class="tot">${swTot != null ? sg(swTot) : ""}</td></tr></thead>
      <tbody>${body}</tbody></table></div>
    <div class="gk-info small" aria-live="polite"></div>
    ${rest.length ? `<div class="small">Niet bewogen: ${rest.map((r) => esc(r.naam)).join(", ")}.</div>` : ""}
    <div class="small gk-leg"><span class="gl d2">−5</span> omlaag <span class="gl u2">+5</span> omhoog <span class="gl n">nieuw</span> in of uit de lijst · <span class="gl onz">&nbsp;&nbsp;</span> stap in een langer venster (weekeinde) · <sup>*</sup> ander laagste product.
      Volgorde: wie het eerst bewoog staat boven. De dag is de dag waarop Moneywise de stap toonde; bij de aanbieder kan hij eerder zijn ingegaan. Tot 7/12 één meting per werkdag, daarna drie per dag.</div>`;
}
// Details van een cel bij klikken of tikken (ook op de telefoon, waar geen zweeftekst is)
document.addEventListener("click", (e) => {
  const td = e.target.closest && e.target.closest(".gk td[data-tip]");
  if (!td) return;
  const info = td.closest(".gk-wrap").nextElementSibling;
  if (info) info.textContent = td.dataset.tip.replaceAll(" | ", " · ");
});
document.addEventListener("keydown", (e) => { if (e.key === "Enter" && e.target.matches && e.target.matches(".gk td[data-tip]")) e.target.click(); });

// ---------- Dossiers (sinds 7-12-2026): verhaallijnen die over weken doorlopen
// Data: dossiers_lijst(), dossier_detail(slug), tabel dossier_momenten. Koppelen gebeurt in de database (zoekregel
// per dossier, trigger op items); het weekoverzicht werkt stand, duiding en open vragen bij.
const ROL = { besluit: "Besluit", standpunt: "Standpunt", cijfers: "Cijfers", aankondiging: "Aankondiging", ontwikkeling: "Ontwikkeling" };
const ROLLEN = Object.keys(ROL);
const SOORT_M = { besluit: "Besluit", ingang: "Gaat in", deadline: "Deadline", stemming: "Stemming", publicatie: "Publicatie", bijeenkomst: "Bijeenkomst", aankondiging: "Aankondiging", horizon: "Vooruitzicht" };
const STATUS = { loopt: "Loopt", besloten: "Besloten", rustig: "Rustig", gesloten: "Gesloten" };
const MNDK = ["jan", "feb", "mrt", "apr", "mei", "jun", "jul", "aug", "sep", "okt", "nov", "dec"];
const vandaag = () => dagVan(Date.now());
const dagenTot = (d) => Math.round((dObj(d) - dObj(vandaag())) / 864e5);
const overTxt = (d) => { const n = dagenTot(d); return n === 0 ? "vandaag" : n === 1 ? "morgen" : n > 0 ? `over ${n} dagen` : n === -1 ? "gisteren" : `${-n} dagen geleden`; };
const mDatum = (m) => m.label || (m.datum ? `${+m.datum.slice(8, 10)} ${MND[+m.datum.slice(5, 7) - 1]} ${m.datum.slice(0, 4)}` : "");
const volgt = (slug) => pref.get("dosVolg", []).includes(slug);
function wisselVolg(slug) {
  const v = pref.get("dosVolg", []);
  pref.set("dosVolg", v.includes(slug) ? v.filter((x) => x !== slug) : [...v, slug]);
  return !v.includes(slug);
}
const ster = (slug) => { const on = volgt(slug); return `<button type="button" class="ster" data-slug="${esc(slug)}" aria-pressed="${on}" title="${on ? "Je volgt dit dossier" : "Volg dit dossier"}" aria-label="${on ? "Niet meer volgen" : "Volg dit dossier"}">${on ? "★" : "☆"}</button>`; };

// Lijst van dossiers in volgorde van de score (database): aantal berichten + 3 per bericht van de afgelopen 7 dagen
let dosLijstCache = null;
function dossierLijst() {
  if (dosLijstCache && Date.now() - dosLijstCache.t < CACHE_MS) return dosLijstCache.p;
  const p = (async () => { const r = await sb.rpc("dossiers_lijst"); if (r.error) dosLijstCache = null; return r; })();
  dosLijstCache = { t: Date.now(), p };
  return p;
}
const dosOptie = (d, sel) => `<option value="${esc(d.slug)}"${sel ? " selected" : ""}>${esc(d.titel)} (${d.n}${d.n7 ? ` · ${d.n7} deze week` : ""})</option>`;
function dosKeuze(lijst, slug) {
  return `<select id="dKies" class="dkies" aria-label="Kies een dossier">${slug ? "" : `<option value="">Bekijk een dossier…</option>`}${lijst.map((d) => dosOptie(d, d.slug === slug)).join("")}</select>`;
}

async function dossiersView(slug) {
  if (slug) return dossierView(decodeURIComponent(slug));
  const my = rid;
  $("#kicker").textContent = "Dossiers"; $("#sub").innerHTML = ""; loading();
  const [{ data: lijst, error }, { data: kom }] = await Promise.all([
    dossierLijst(),
    safe(sb.from("dossier_momenten").select("datum,datum_label,titel,soort,zeker,dossiers(slug,titel)").gt("datum", vandaag()).order("datum").limit(80)),
  ]);
  if (my !== rid) return;
  if (error) return fail(error);
  if (!lijst || !lijst.length) { main.innerHTML = `<div class="empty">Nog geen dossiers.</div>`; return; }
  $("#sub").innerHTML = `${lijst.length} dossiers<span class="lang"><br>${(kom || []).length} momenten in aantocht</span>`;
  const f = pref.get("dosLabels", []);
  main.innerHTML = `<div class="bar">
      <div class="lf" role="group" aria-label="Toon dossiers voor"><span class="small">Voor:</span>${LABELS.map((l) => `<button type="button" class="pill-btn ${l}" data-l="${l}" aria-pressed="${f.includes(l)}">${l}</button>`).join("")}</div>
      <label class="small dvolg"><input type="checkbox" id="dvolg"${pref.get("dosAlleenVolg", false) ? " checked" : ""}> alleen gevolgd</label>
      <span class="grow"></span>${dosKeuze(lijst, null)}${pdfKnoppen()}
    </div>
    <div class="wrap">
      <section class="komt" aria-label="Wat komt eraan"><div class="dsec-t">Wat komt eraan <span class="small">besluiten, deadlines en data uit alle dossiers</span></div><div id="komtSvg"></div><div id="komtLater" class="small"></div></section>
      <div class="dgrid" id="dgrid"></div>
      <div class="foot">Een dossier bundelt alle berichten over één onderwerp, ook als ze weken uit elkaar liggen. Nieuwe berichten worden direct gekoppeld via een zoekregel per dossier; het weekoverzicht van vrijdag werkt de stand van zaken, de duiding en de open vragen bij. <b>Volgorde:</b> aantal berichten plus 3 voor elk bericht van de afgelopen 7 dagen; zo staan de grootste dossiers vooraan en schuift een dossier met nieuws deze week naar voren. Met ☆ volg je een dossier: berichten ervan krijgen in de dagweergave een gemarkeerd label, en met "alleen gevolgd" zie je alleen die dossiers.</div>
    </div>`;
  const teken = () => {
    const fl = pref.get("dosLabels", []), alleen = $("#dvolg").checked;
    const vs = pref.get("dosVolg", []);
    // volgorde komt uit de database (score); filters halen alleen dossiers weg
    const zicht = lijst.map((d, k) => ({ ...d, plek: k + 1 })).filter((d) => (!fl.length || (d.labels || []).some((l) => fl.includes(l)))
      && (!alleen || vs.includes(d.slug)));
    zichtbaar = zicht;
    $("#dgrid").innerHTML = zicht.map((d) => dossierKaart(d, vs.includes(d.slug))).join("") || `<div class="empty">Geen dossiers in deze selectie.</div>`;
  };
  main.querySelectorAll(".lf .pill-btn").forEach((b) => (b.onclick = () => {
    b.setAttribute("aria-pressed", b.getAttribute("aria-pressed") !== "true");
    pref.set("dosLabels", [...main.querySelectorAll('.lf .pill-btn[aria-pressed="true"]')].map((x) => x.dataset.l));
    teken();
  }));
  $("#dvolg").onchange = (e) => { pref.set("dosAlleenVolg", e.target.checked); teken(); };
  $("#dKies").onchange = (e) => { if (e.target.value) location.hash = "#dossiers/" + e.target.value; };
  let zichtbaar = lijst;
  const maakOverzicht = () => pdfOverzicht(zichtbaar, kom || []);  // de PDF volgt de filters op het scherm
  $("#dPdf").onclick = (e) => pdfKnop(e.currentTarget, maakOverzicht);
  $("#dPdfDl").onclick = (e) => pdfKnop(e.currentTarget, maakOverzicht);
  jspdfVoorladen();
  $("#dgrid").onclick = (e) => {
    const s = e.target.closest(".ster");
    if (s) { wisselVolg(s.dataset.slug); teken(); return; }
    const k = e.target.closest(".dkaart");
    if (k && !e.target.closest("a")) location.hash = "#dossiers/" + k.dataset.slug;
  };
  teken();
  KOMT = kom || [];
  komendTeken();
}
let KOMT = null;

function dossierKaart(d, volg) {
  const bezoek = pref.get("dosBezoek", {})[d.slug];
  const nieuw = bezoek && d.laatste && d.laatste > dagVan(bezoek);
  const w = d.weken || [], max = Math.max(1, ...w);
  const spark = `<svg class="dspark" viewBox="0 0 120 30" aria-hidden="true">${w.map((n, i) => { const h = n ? Math.max(3, (n / max) * 28) : 1.5; return `<rect x="${i * 10 + 1}" y="${30 - h}" width="8" height="${h}" rx="1.5" class="${n ? "on" : ""}${i === w.length - 1 ? " nu" : ""}"/>`; }).join("")}</svg>`;
  const v = d.volgende;
  return `<article class="dkaart${volg ? " volg" : ""}" data-slug="${esc(d.slug)}">
    <div class="dk-top">${d.plek ? `<span class="dplek" title="Plek in de volgorde (score ${d.score})">${d.plek}</span>` : ""}<span class="dstat ${esc(d.status)}">${STATUS[d.status] || ""}</span>${pills(d.labels)}${nieuw ? `<span class="nieuw">nieuw</span>` : ""}<span class="grow"></span>${ster(d.slug)}</div>
    <h3><a href="#dossiers/${esc(d.slug)}">${esc(d.titel)}</a></h3>
    <p class="dk-kern">${esc(d.kern)}</p>
    <div class="dk-mid">${spark}<div class="small"><b>${d.n}</b> berichten${d.n7 ? ` · <b class="dweek">${d.n7} deze week</b>` : ""}${d.laatste ? `<br>laatst ${esc(kort(d.laatste))}` : ""}</div></div>
    ${(d.recent || []).length ? `<ul class="dk-recent">${d.recent.map((r) => `<li><span class="small">${esc(dm(r.datum))}</span> ${esc(r.kop)}</li>`).join("")}</ul>` : ""}
    ${v ? `<div class="dk-volg${v.zeker ? "" : " onzeker"}"><span class="dia ${esc(v.soort)}" aria-hidden="true"></span><b>${esc(v.label || dm(v.datum))}</b> ${esc(v.titel)}${v.label ? "" : ` <span class="small">· ${esc(overTxt(v.datum))}</span>`}</div>` : ""}
  </article>`;
}

// Strook "Wat komt eraan": alle komende momenten op één as (tot ±7 maanden; later als lijst)
function komendTeken() {
  const box = document.getElementById("komtSvg");
  if (!box || !KOMT) return;
  const kom = KOMT.filter((m) => m.dossiers).map((m) => ({ ...m, label: m.label || m.datum_label }));
  if (!kom.length) { box.innerHTML = `<div class="small">Geen komende momenten bekend.</div>`; return; }
  const W = Math.max(320, Math.round(box.clientWidth || 900)), mob = W < 560;
  const t0 = dObj(vandaag()).getTime(), grens = t0 + 213 * 864e5;
  const binnen = kom.filter((m) => dObj(m.datum).getTime() <= grens), later = kom.filter((m) => dObj(m.datum).getTime() > grens);
  const t1 = Math.max(t0 + 45 * 864e5, ...binnen.map((m) => dObj(m.datum).getTime())) + 6 * 864e5;
  const L = 8, R = W - 8, X = (t) => L + ((t - t0) / (t1 - t0)) * (R - L);
  const rijH = mob ? 30 : 32, maxRij = mob ? 5 : 4;
  const rijen = []; const lab = [];
  binnen.forEach((m) => {
    const x = X(dObj(m.datum).getTime());
    const tekst = m.titel.length > (mob ? 34 : 46) ? m.titel.slice(0, mob ? 32 : 44) + "…" : m.titel;
    const w = Math.max(tekst.length * 6.1, m.dossiers.titel.length * 5.6) + 10;
    const links = x + w > R;
    const a = links ? x - w : x, b = links ? x : x + w;
    let r = rijen.findIndex((eind) => eind < a - 4);
    if (r < 0 && rijen.length < maxRij) { r = rijen.length; rijen.push(-1e9); }
    if (r >= 0) rijen[r] = b;
    lab.push({ m, x, r, links, tekst });
  });
  const AX = 14 + rijen.length * rijH + 14, H = AX + 26;
  let g = "";
  for (let d = new Date(t0); d.getTime() <= t1; d.setDate(d.getDate() + 1)) {
    if (d.getDate() !== 1) continue;
    const x = X(d.getTime());
    g += `<line class="kg" x1="${x}" x2="${x}" y1="8" y2="${AX}"/><text class="kt" x="${x + 3}" y="${AX + 16}">${MNDK[d.getMonth()]}${d.getMonth() === 0 ? " " + d.getFullYear() : ""}</text>`;
  }
  g += `<line class="kas" x1="${L}" x2="${R}" y1="${AX}" y2="${AX}"/><text class="kt nu" x="${L}" y="${AX + 16}">vandaag</text>`;
  const items = lab.map((o) => {
    const y = 14 + o.r * rijH;
    const href = `#dossiers/${esc(o.m.dossiers.slug)}`;
    const tip = `${mDatum(o.m)} · ${o.m.dossiers.titel}: ${o.m.titel}`;
    const mk = `<a href="${href}"><title>${esc(tip)}</title><rect class="kd ${esc(o.m.soort)}${o.m.zeker ? "" : " onz"}" x="${o.x - 5}" y="${AX - 5}" width="10" height="10" transform="rotate(45 ${o.x} ${AX})"/></a>`;
    if (o.r < 0) return mk;
    const anker = o.links ? "end" : "start", tx = o.links ? o.x - 4 : o.x + 4;
    return `<line class="kl" x1="${o.x}" x2="${o.x}" y1="${y + 4}" y2="${AX - 6}"/>${mk}<a href="${href}" class="ka"><title>${esc(tip)}</title><text x="${tx}" y="${y}" text-anchor="${anker}" class="kdt">${esc(o.m.label || dm(o.m.datum))} · ${esc(o.m.dossiers.titel)}</text><text x="${tx}" y="${y + 13}" text-anchor="${anker}" class="kti">${esc(o.tekst)}</text></a>`;
  }).join("");
  box.innerHTML = `<svg viewBox="0 0 ${W} ${H}" role="img" aria-label="Komende momenten uit alle dossiers op een tijdas">${g}${items}</svg>`;
  $("#komtLater").innerHTML = later.length ? `<b>Verder weg:</b> ${later.map((m) => `<a href="#dossiers/${esc(m.dossiers.slug)}">${esc(mDatum(m))}: ${esc(m.titel)}</a>`).join(" · ")}` : "";
}

// ---------- Eén dossier
let DOS = null;
async function dossierView(slug) {
  const my = rid;
  $("#kicker").textContent = "Dossier"; $("#sub").innerHTML = ""; loading();
  const [{ data, error }, { data: lijst }] = await Promise.all([sb.rpc("dossier_detail", { p_slug: slug }), safe(dossierLijst())]);
  if (my !== rid) return;
  if (error) return fail(error);
  if (!data) { main.innerHTML = `<div class="empty">Dit dossier bestaat niet (meer). <a href="#dossiers">Naar alle dossiers</a></div>`; return; }
  const d = data.dossier, items = data.items || [], mom = data.momenten || [];
  const bezoeken = pref.get("dosBezoek", {}), vorig = bezoeken[slug] || null;
  bezoeken[slug] = new Date().toISOString(); pref.set("dosBezoek", bezoeken);
  DOS = { d, items, mom, vorig, rollen: new Set(ROLLEN), speler: null, nieuw: false };
  $("#sub").innerHTML = `<span class="kort">${esc(d.titel)}</span><span class="lang">${items.length} berichten</span>`;
  const t = vandaag();
  const komend = mom.filter((m) => m.datum > t), volgende = komend[0];
  const besluiten = items.filter((i) => i.rol === "besluit").length;
  const eerste = items.length ? items[0].nieuws_datum : null, laatste = items.length ? items[items.length - 1].nieuws_datum : null;
  const naStand = d.stand_bijgewerkt ? items.filter((i) => i.created_at > d.stand_bijgewerkt).length : 0;
  const nieuwSinds = vorig ? items.filter((i) => i.created_at > vorig).length : 0;
  const tegel = (t1, v, s) => `<div class="dtegel"><div class="small">${t1}</div><div class="dv">${v}</div><div class="small">${s}</div></div>`;
  const L = lijst || [], k = L.findIndex((x) => x.slug === slug);
  const vorigD = k > 0 ? L[k - 1] : null, volgD = k >= 0 && k < L.length - 1 ? L[k + 1] : null;
  main.innerHTML = `<div class="bar dbar"><a href="#dossiers" class="btn ghost nav" title="Alle dossiers"><span aria-hidden="true">▦</span><span class="lt"> Overzicht</span></a>
      <button type="button" class="btn ghost nav" id="dVorig" ${vorigD ? "" : "disabled"} aria-label="Vorig dossier${vorigD ? ": " + esc(vorigD.titel) : ""}"><span aria-hidden="true">←</span></button>
      ${L.length ? dosKeuze(L, slug) : ""}
      <button type="button" class="btn ghost nav" id="dVolg" ${volgD ? "" : "disabled"} aria-label="Volgend dossier${volgD ? ": " + esc(volgD.titel) : ""}"><span aria-hidden="true">→</span></button>
      <span class="grow"></span>${ster(slug)}<button type="button" class="btn ghost" id="dDeel" title="Kopieer de link naar dit dossier">Deel link</button>${pdfKnoppen()}</div>
    <header class="dhero">
      <div class="dh-k"><span class="dstat ${esc(d.status)}">${STATUS[d.status] || ""}</span>${pills(d.labels)}${nieuwSinds ? `<span class="nieuw">${nieuwSinds} nieuw sinds je vorige bezoek</span>` : ""}</div>
      <h2>${esc(d.titel)}</h2>
      <p class="dkern">${esc(d.kern)}</p>
      <div class="dtegels">
        ${tegel("Berichten", items.length, eerste ? `sinds ${esc(dm(eerste))}` : "")}
        ${tegel("Besluiten", besluiten, `${mom.filter((m) => m.datum <= t).length} momenten achter de rug`)}
        ${volgende ? tegel("Volgende moment", esc(volgende.label || dm(volgende.datum)), esc(volgende.titel)) : tegel("Volgende moment", "–", "niets gepland")}
        ${tegel("Laatste bericht", laatste ? esc(dm(laatste)) : "–", laatste ? esc(overTxt(laatste)) : "")}
      </div>
    </header>
    <section class="dtijd" aria-label="Tijdlijn"><div class="dsec-t">Tijdlijn <span class="small">elke stip is een bericht, ◆ een moment; klik om naar het bericht te gaan</span></div><div id="dtl"></div>
      <div class="dleg small">${ROLLEN.map((r) => `<span><i class="rdot ${r}"></i>${ROL[r]}</span>`).join("")}<span><i class="rdia"></i>Moment</span><span><i class="rdia leeg"></i>Moment in aantocht</span></div></section>
    <div class="dlayout">
      <section class="dstandbox">
        <div class="dsec-t">Stand van zaken</div>
        <div class="dstand">${esc(d.stand || "Nog geen samenvatting.")}</div>
        <div class="small">Bijgewerkt ${d.stand_bijgewerkt ? esc(tijdDag(d.stand_bijgewerkt)) : "–"}${d.stand_door ? ` door ${esc(d.stand_door)}` : ""}${naStand ? ` · daarna ${naStand} ${naStand === 1 ? "nieuw bericht" : "nieuwe berichten"}, gemarkeerd in de verhaallijn` : ""}</div>
      </section>
      <section class="dmain">
        <div class="dsec-t" id="verhaalKop">Verhaallijn</div>
        <div class="dfilt" role="group" aria-label="Filter de verhaallijn">${ROLLEN.filter((r) => items.some((i) => i.rol === r)).map((r) => `<button type="button" class="rchip ${r}" data-rol="${r}" aria-pressed="true">${ROL[r]} <b>${items.filter((i) => i.rol === r).length}</b></button>`).join("")}
          ${nieuwSinds ? `<button type="button" class="rchip nw" id="dNieuw" aria-pressed="false">Alleen nieuw</button>` : ""}<span id="dSpelerF"></span></div>
        <div id="dverhaal"></div>
      </section>
      <aside class="dside">
        ${d.betekenis ? `<div class="dbet"><div class="dsec-t">Wat betekent het voor ons</div><p>${esc(d.betekenis)}</p><div class="small">Duiding door Claude op basis van de berichten in dit dossier; geen standpunt van de organisatie.</div></div>` : ""}
        ${(d.open_vragen || []).length ? `<div class="dsec-t">Open vragen</div><ul class="dvragen">${d.open_vragen.map((v) => `<li>${esc(v)}</li>`).join("")}</ul>` : ""}
        ${komend.length ? `<div class="dsec-t">Wat komt</div><ul class="dkomt">${komend.map((m) => `<li class="${m.zeker ? "" : "onzeker"}"><span class="dia ${esc(m.soort)}" aria-hidden="true"></span><div><b>${esc(mDatum(m))}</b>${m.label ? "" : ` <span class="small">${esc(overTxt(m.datum))}</span>`}<br>${esc(m.titel)} <span class="small">· ${SOORT_M[m.soort] || ""}${m.zeker ? "" : ", datum onzeker"}</span></div></li>`).join("")}</ul>` : ""}
        ${(d.spelers || []).length ? `<div class="dsec-t">Spelers <span class="small">klik om te filteren</span></div><div class="dspelers">${d.spelers.map((s) => `<button type="button" class="spl" data-s="${esc(s)}">${esc(s)}</button>`).join("")}</div>` : ""}
        ${(data.linkedin || []).length ? `<div class="dsec-t">Stemmen op LinkedIn</div>${data.linkedin.map((p) => `<div class="dli"><b>${esc(p.auteur)}</b>${p.functie ? ` <span class="small">${esc(p.functie)}</span>` : ""}<div>${esc(p.kern)}</div><div class="small">${esc(dm(dagVan(p.post_datum)))}${safeUrl(p.post_url) ? ` · <a href="${esc(p.post_url)}" target="_blank" rel="noopener noreferrer">bekijk</a>` : ""}</div></div>`).join("")}` : ""}
        ${(data.verwant || []).length ? `<div class="dsec-t">Verwante dossiers</div><ul class="dverw">${data.verwant.map((v) => `<li><a href="#dossiers/${esc(v.slug)}">${esc(v.titel)}</a> <span class="small">${v.n} ${v.n === 1 ? "bericht" : "berichten"} gedeeld</span></li>`).join("")}</ul>` : ""}
        <details class="uitleg"><summary>Hoe werkt dit dossier?</summary><div class="small">Berichten worden automatisch gekoppeld met een zoekregel op kop, tekst en categorie; dubbele en verkeerde treffers worden met de hand uitgezet. De rol (besluit, standpunt, cijfers, aankondiging, ontwikkeling) wordt afgeleid uit de tekst. Stand van zaken, duiding, open vragen en momenten worden elke vrijdag door het weekoverzicht bijgewerkt. Momenten met een onzekere datum staan gestippeld.</div></details>
      </aside>
    </div>`;
  verhaalTeken();
  tijdlijnTeken();
  const kies = document.getElementById("dKies");
  if (kies) kies.onchange = (e) => (location.hash = "#dossiers/" + e.target.value);
  $("#dVorig").onclick = () => vorigD && (location.hash = "#dossiers/" + vorigD.slug);
  $("#dVolg").onclick = () => volgD && (location.hash = "#dossiers/" + volgD.slug);
  $("#dPdf").onclick = (e) => pdfKnop(e.currentTarget, pdfDossier);
  $("#dPdfDl").onclick = (e) => pdfKnop(e.currentTarget, pdfDossier);
  jspdfVoorladen();
  const sterKlik = () => { wisselVolg(slug); main.querySelector(".bar .ster").outerHTML = ster(slug); main.querySelector(".bar .ster").onclick = sterKlik; };
  main.querySelector(".bar .ster").onclick = sterKlik;
  $("#dDeel").onclick = async (e) => {
    const url = `${location.origin}${location.pathname}#dossiers/${slug}`;
    const txt = `Dossier ${d.titel}\n${d.kern}\n${url}`;
    let ok = false;
    try { await navigator.clipboard.writeText(txt); ok = true; } catch {
      const ta = document.createElement("textarea"); ta.value = txt; ta.style.position = "fixed"; ta.style.opacity = "0";
      document.body.appendChild(ta); ta.select(); try { ok = document.execCommand("copy"); } catch { ok = false; } ta.remove();
    }
    e.target.textContent = ok ? "Gekopieerd ✓" : "Kopiëren lukte niet"; setTimeout(() => (e.target.textContent = "Deel link"), 2000);
  };
  main.querySelectorAll(".dfilt .rchip[data-rol]").forEach((b) => (b.onclick = () => {
    const on = b.getAttribute("aria-pressed") !== "true"; b.setAttribute("aria-pressed", on);
    on ? DOS.rollen.add(b.dataset.rol) : DOS.rollen.delete(b.dataset.rol); verhaalTeken();
  }));
  const nw = document.getElementById("dNieuw");
  if (nw) nw.onclick = () => { DOS.nieuw = nw.getAttribute("aria-pressed") !== "true"; nw.setAttribute("aria-pressed", DOS.nieuw); verhaalTeken(); };
  main.querySelectorAll(".spl").forEach((b) => (b.onclick = () => {
    DOS.speler = DOS.speler === b.dataset.s ? null : b.dataset.s;
    main.querySelectorAll(".spl").forEach((x) => x.classList.toggle("on", x.dataset.s === DOS.speler));
    verhaalTeken();
    document.getElementById("verhaalKop").scrollIntoView({ block: "start", behavior: rustig() ? "auto" : "smooth" });
  }));
}

// Verhaallijn: berichten en momenten per maand, toekomst apart onderaan
function verhaalTeken() {
  const { d, items, mom, vorig } = DOS, t = vandaag();
  const spl = DOS.speler ? DOS.speler.toLowerCase() : null;
  const sleutel = (s) => s.toLowerCase().replace(/^(ministerie van|de)\s+/, "");
  const zicht = items.filter((i) => DOS.rollen.has(i.rol) && (!DOS.nieuw || (vorig && i.created_at > vorig))
    && (!spl || ((i.kop || "") + " " + i.zin + " " + (i.bron_naam || "")).toLowerCase().includes(sleutel(spl))));
  $("#dSpelerF").innerHTML = DOS.speler ? `<button type="button" class="rchip on" id="dSplUit">${esc(DOS.speler)} ✕</button>` : "";
  const su = document.getElementById("dSplUit");
  if (su) su.onclick = () => { DOS.speler = null; main.querySelectorAll(".spl").forEach((x) => x.classList.remove("on")); verhaalTeken(); };
  const momPerItem = new Map();
  mom.forEach((m) => { if (m.item_id) { if (!momPerItem.has(m.item_id)) momPerItem.set(m.item_id, []); momPerItem.get(m.item_id).push(m); } });
  // tijdlijn van regels: berichten + momenten zonder bericht (verleden)
  const regels = zicht.map((i) => ({ datum: i.nieuws_datum, i }))
    .concat(spl || DOS.nieuw ? [] : mom.filter((m) => !m.item_id && m.datum <= t).map((m) => ({ datum: m.datum, m })))
    .sort((a, b) => a.datum.localeCompare(b.datum) || (a.m ? -1 : 1));
  let maand = "", h = "";
  regels.forEach((r) => {
    const mk = r.datum.slice(0, 7);
    if (mk !== maand) { maand = mk; h += `<div class="vmaand">${MND[+mk.slice(5, 7) - 1]} ${mk.slice(0, 4)}</div>`; }
    if (r.m) { h += `<div class="vm"><div class="ve-d"><b>${+r.datum.slice(8, 10)}</b><span>${MNDK[+r.datum.slice(5, 7) - 1]}</span></div><div class="vm-b"><span class="dia ${esc(r.m.soort)}" aria-hidden="true"></span><b>${esc(r.m.titel)}</b> <span class="small">· ${SOORT_M[r.m.soort] || ""}</span></div></div>`; return; }
    const i = r.i;
    const naStand = d.stand_bijgewerkt && i.created_at > d.stand_bijgewerkt;
    const nieuw = vorig && i.created_at > vorig;
    const ms = (momPerItem.get(i.id) || []).filter((m) => m.datum <= t);
    const sub = i.waarom ? `<div class="why"><b>Waarom relevant:</b> ${esc(i.waarom)}</div>` : i.impact ? `<div class="why"><b>Impact:</b> ${esc(i.impact)}</div>` : "";
    h += `<div class="ve r-${esc(i.rol)}${i.sectie === "top" ? " top1" : ""}${naStand ? " na" : ""}" id="d${esc(i.id)}">
      <div class="ve-d"><b>${+i.nieuws_datum.slice(8, 10)}</b><span>${MNDK[+i.nieuws_datum.slice(5, 7) - 1]}</span></div>
      <div class="ve-b">${ms.map((m) => `<div class="ve-m"><span class="dia ${esc(m.soort)}" aria-hidden="true"></span>${esc(m.titel)}</div>`).join("")}
        <div class="ve-t"><span class="rol ${esc(i.rol)}">${ROL[i.rol] || ""}</span>${i.sectie === "top" ? `<span class="tag">topbericht</span>` : ""}${nieuw ? `<span class="nieuw">nieuw</span>` : ""}${naStand && !nieuw ? `<span class="tag">na de stand</span>` : ""}</div>
        ${i.kop ? `<div class="ve-k">${esc(i.kop)}</div>` : ""}<div>${esc(i.zin)}</div>${sub}
        ${meta(pills(i.labels), src(i.bron_naam, i.bron_url), `<a href="#${esc(i.ed_soort)}/${esc(i.ed_datum)}/i${esc(i.id)}">in de ${i.ed_soort === "week" ? "weekeditie" : "editie"} van ${esc(kort(i.ed_datum))}</a>`)}${ctxPlek(i.bron_url)}</div></div>`;
  });
  const komend = mom.filter((m) => m.datum > t);
  if (komend.length && !spl && !DOS.nieuw) {
    h += `<div class="vmaand toek">In aantocht</div>` + komend.map((m) => `<div class="vm toek${m.zeker ? "" : " onzeker"}"><div class="ve-d"><b>${m.label ? "" : +m.datum.slice(8, 10)}</b><span>${m.label ? esc(m.label) : MNDK[+m.datum.slice(5, 7) - 1] + " " + m.datum.slice(2, 4)}</span></div><div class="vm-b"><span class="dia ${esc(m.soort)}" aria-hidden="true"></span><b>${esc(m.titel)}</b> <span class="small">· ${SOORT_M[m.soort] || ""}${m.label ? "" : " · " + esc(overTxt(m.datum))}</span></div></div>`).join("");
  }
  $("#dverhaal").innerHTML = h || `<div class="small" style="padding:12px 0">Geen berichten in deze selectie${DOS.speler ? `: geen bericht noemt „${esc(DOS.speler)}” letterlijk` : ""}.</div>`;
}

// Tijdlijn: een baan per rol plus een baan voor momenten; de toekomst gearceerd; ver weg in een eigen vak
function tijdlijnTeken() {
  const box = document.getElementById("dtl");
  if (!box || !DOS) return;
  const { items, mom } = DOS, t = vandaag();
  const W = Math.max(320, Math.round(box.clientWidth || 900)), mob = W < 560;
  const LBL = mob ? 0 : 92, L = LBL + 8, VER = 74, R = W - VER - 10;
  const banen = ["moment", ...ROLLEN.filter((r) => items.some((i) => i.rol === r))];
  const BH = mob ? 22 : 24, TOP = 10, H = TOP + banen.length * BH + 28;
  const ts = (s) => dObj(s).getTime();
  const nu = ts(t), max = nu + 200 * 864e5;
  const alle = items.map((i) => ts(i.nieuws_datum)).concat(mom.map((m) => ts(m.datum)).filter((x) => x <= max));
  const t0 = Math.min(nu, ...alle) - 4 * 864e5, t1 = Math.max(nu + 20 * 864e5, ...alle) + 5 * 864e5;
  const X = (x) => L + ((x - t0) / (t1 - t0)) * (R - L);
  const Y = (b) => TOP + banen.indexOf(b) * BH + BH / 2;
  let g = `<rect class="tfut" x="${X(nu)}" y="${TOP - 4}" width="${R - X(nu)}" height="${banen.length * BH + 8}"/>`;
  banen.forEach((b, k) => {
    g += `<line class="tbaan" x1="${L}" x2="${R}" y1="${Y(b)}" y2="${Y(b)}"/>`;
    if (!mob) g += `<text class="tbl" x="${LBL}" y="${Y(b) + 4}" text-anchor="end">${b === "moment" ? "Momenten" : ROL[b]}</text>`;
  });
  for (let d = new Date(t0); d.getTime() <= t1; d.setDate(d.getDate() + 1)) {
    if (d.getDate() !== 1 && !(d.getDate() === 15 && !mob)) continue;
    const x = X(d.getTime());
    g += `<line class="tgr${d.getDate() === 1 ? " m" : ""}" x1="${x}" x2="${x}" y1="${TOP - 4}" y2="${H - 22}"/><text class="tt" x="${x}" y="${H - 8}">${d.getDate() === 1 ? MNDK[d.getMonth()] + (d.getMonth() === 0 ? " " + String(d.getFullYear()).slice(2) : "") : "15"}</text>`;
  }
  g += `<line class="tnu" x1="${X(nu)}" x2="${X(nu)}" y1="${TOP - 8}" y2="${H - 22}"/><text class="tnut" x="${X(nu) + 3}" y="${TOP - 1}">vandaag</text>`;
  // berichten: stippen; meerdere op dezelfde dag in dezelfde baan schuiven op
  const tel = new Map();
  const dots = items.map((i) => {
    const k = i.rol + i.nieuws_datum, n = tel.get(k) || 0; tel.set(k, n + 1);
    const x = X(ts(i.nieuws_datum)) + (n % 2 ? 1 : -1) * Math.ceil(n / 2) * 5;
    return `<circle class="tdot ${esc(i.rol)}${i.sectie === "top" ? " top1" : ""}" data-id="${esc(i.id)}" cx="${x}" cy="${Y(i.rol)}" r="${i.sectie === "top" ? 6 : 4.5}"><title>${esc(dm(i.nieuws_datum) + " · " + (i.kop || i.zin).slice(0, 110))}</title></circle>`;
  }).join("");
  // momenten: ruiten; ver weg in het vak rechts
  const ver = mom.filter((m) => ts(m.datum) > max);
  const ruit = (x, y, m) => `<rect class="tdia ${m.datum > t ? "toek" : ""}${m.zeker ? "" : " onz"}" ${m.item_id ? `data-id="${esc(m.item_id)}"` : ""} x="${x - 5}" y="${y - 5}" width="10" height="10" transform="rotate(45 ${x} ${y})"><title>${esc(mDatum(m) + " · " + m.titel)}</title></rect>`;
  const ruiten = mom.filter((m) => ts(m.datum) <= max).map((m) => ruit(X(ts(m.datum)), Y("moment"), m)).join("");
  let verG = "";
  if (ver.length) {
    const vx = R + 12;
    verG = `<rect class="tver" x="${vx}" y="${TOP - 4}" width="${VER - 4}" height="${banen.length * BH + 8}" rx="6"/><text class="tt" x="${vx + (VER - 4) / 2}" y="${H - 8}">later</text>`
      + ver.map((m, k) => ruit(vx + 14 + (k % 3) * 20, Y("moment") + Math.floor(k / 3) * 18, m)).join("")
      + `<text class="tvt" x="${vx + (VER - 4) / 2}" y="${Y("moment") + 30}" text-anchor="middle">${esc([...new Set(ver.map((m) => m.datum.slice(0, 4)))].join("–"))}</text>`;
  }
  box.innerHTML = `<svg viewBox="0 0 ${W} ${H}" role="img" aria-label="Tijdlijn van het dossier: berichten per rol en momenten">${g}${ruiten}${dots}${verG}</svg>`;
  box.onclick = (e) => {
    const el = e.target.closest("[data-id]");
    if (!el) return;
    const doel = document.getElementById("d" + el.dataset.id);
    if (!doel) { DOS.rollen = new Set(ROLLEN); DOS.speler = null; DOS.nieuw = false; verhaalTeken(); }
    const d2 = document.getElementById("d" + el.dataset.id);
    if (d2) { d2.scrollIntoView({ block: "center", behavior: rustig() ? "auto" : "smooth" }); d2.classList.remove("flash"); void d2.offsetWidth; d2.classList.add("flash"); }
  };
}
let dosResize = null;
window.addEventListener("resize", () => { clearTimeout(dosResize); dosResize = setTimeout(() => { if (location.hash.startsWith("#dossiers/")) tijdlijnTeken(); else if (location.hash.startsWith("#dossiers")) komendTeken(); }, 220); });

// ---------- PDF van het dossieroverzicht of van één dossier, en mailen (sinds 7-12-2026)
// De PDF wordt in de browser gemaakt met jsPDF (zelf gehost, pas geladen bij gebruik). Mailen: waar het systeem
// bestanden kan delen (telefoon, Chrome/Edge op Windows) gaat de PDF via het deelmenu naar de mailapp, als bijlage.
// Anders wordt de PDF gedownload en opent het mailprogramma met onderwerp en tekst; de bijlage voeg je zelf toe
// (een mailto-link kan geen bijlage meegeven).
const JSPDF_SRC = "vendor/jspdf-4.2.1.umd.min.js";
const JSPDF_SRI = "sha384-qovJwSBbRDPP5cEjCp8S0UP66wrvnjaa60XMOGzTNanrThcrGfXfnZkvgY8N1KT3";
let jspdfLaden = null;
function laadJsPDF() {
  if (window.jspdf && window.jspdf.jsPDF) return Promise.resolve(window.jspdf.jsPDF);
  if (!jspdfLaden) jspdfLaden = new Promise((ok, nee) => {
    const s = document.createElement("script");
    s.src = JSPDF_SRC; s.integrity = JSPDF_SRI; s.crossOrigin = "anonymous";
    s.onload = () => (window.jspdf && window.jspdf.jsPDF ? ok(window.jspdf.jsPDF) : nee(new Error("jsPDF niet beschikbaar")));
    s.onerror = () => { jspdfLaden = null; nee(new Error("jsPDF kon niet worden geladen")); };
    document.head.appendChild(s);
  });
  return jspdfLaden;
}
// De standaardletter van een PDF kent alleen Windows-1252: andere tekens omzetten of weglaten
const WINANSI = new Set("€‚ƒ„…†‡ˆ‰Š‹ŒŽ‘’“”•–—˜™š›œžŸ");
const pdfT = (s) => String(s ?? "").replace(/−/g, "-").replace(/→/g, "->").replace(/[★☆]/g, "*").replace(/ /g, " ")
  .replace(/[^\x00-\xFF]/gu, (c) => (WINANSI.has(c) ? c : ""));
const bestandsnaam = (s) => s.normalize("NFC").replace(/[^\p{L}\p{N} ._-]/gu, "").replace(/\s+/g, " ").trim();
const GRIJS = [100, 116, 139], DONKER = [15, 23, 42], INDIGO = [49, 46, 129];

function pdfSchrijver(jsPDF) {
  const doc = new jsPDF({ unit: "mm", format: "a4" });
  const W = 210, H = 297, M = 18, B = W - 2 * M, ONDER = H - 18;
  let y = M;
  const ruimte = (h) => { if (y + h > ONDER) { doc.addPage(); y = M; } };
  const zet = (size, stijl, kleur) => { doc.setFont("helvetica", stijl); doc.setFontSize(size); doc.setTextColor(...kleur); };
  const lh = (size, f = 1.38) => size * 0.3528 * f;
  const tekst = (t, { size = 10, stijl = "normal", kleur = DONKER, x = 0, na = 1.6 } = {}) => {
    if (!t) return;
    zet(size, stijl, kleur);
    doc.splitTextToSize(pdfT(t), B - x).forEach((r) => { ruimte(lh(size)); doc.text(r, M + x, y + lh(size) * 0.78); y += lh(size); });
    y += na;
  };
  const kop = (t) => { ruimte(14); y += 1; tekst(t.toUpperCase(), { size: 7.5, stijl: "bold", kleur: GRIJS, na: 0.8 }); };
  const opsom = (items, size = 9.5) => items.forEach((t) => {
    zet(size, "normal", DONKER);
    doc.splitTextToSize(pdfT(t), B - 5).forEach((r, k) => { ruimte(lh(size)); if (!k) doc.text("•", M + 1, y + lh(size) * 0.78); doc.text(r, M + 5, y + lh(size) * 0.78); y += lh(size); });
    y += 0.8;
  });
  // twee kolommen: links een datum, rechts de tekst (met optioneel een vet begin); de eerste regel wordt apart
  // afgebroken, zodat het vette deel en de gewone tekst samen precies passen
  const rij = (links, vet, rest, { size = 9.5, breedte = 26 } = {}) => {
    const bw = B - breedte, x0 = M + breedte;
    const regels = [];  // [{vet, tekst}]
    zet(size, "bold", DONKER);
    const vetR = vet ? doc.splitTextToSize(pdfT(vet), bw) : [];
    vetR.forEach((r) => regels.push({ vet: r, tekst: "" }));
    let restT = pdfT(rest || "").trim();
    if (restT) {
      zet(size, "normal", DONKER);
      if (regels.length) {
        const laatste = regels[regels.length - 1];
        zet(size, "bold", DONKER); const wv = doc.getTextWidth(laatste.vet) + size * 0.3528 * 0.6;
        zet(size, "normal", DONKER);
        const ruimteOver = bw - wv;
        if (ruimteOver > 20) {
          const eerste = doc.splitTextToSize(restT, ruimteOver)[0] || "";
          laatste.tekst = eerste; laatste.x = wv;
          restT = restT.slice(eerste.length).trim();
        }
      }
      if (restT) doc.splitTextToSize(restT, bw).forEach((r) => regels.push({ vet: "", tekst: r }));
    }
    ruimte(lh(size) * Math.min(regels.length, 2));
    zet(size, "bold", GRIJS); doc.text(pdfT(links), M, y + lh(size) * 0.78);
    regels.forEach((r) => {
      ruimte(lh(size));
      const yy = y + lh(size) * 0.78;
      if (r.vet) { zet(size, "bold", DONKER); doc.text(r.vet, x0, yy); }
      if (r.tekst) { zet(size, "normal", DONKER); doc.text(r.tekst, x0 + (r.vet ? r.x || 0 : 0), yy); }
      y += lh(size);
    });
    y += 1;
  };
  const lijn = () => { ruimte(4); y += 1; doc.setDrawColor(203, 213, 225); doc.setLineWidth(0.3); doc.line(M, y, W - M, y); y += 4; };
  const voet = (titel) => {
    const n = doc.getNumberOfPages();
    for (let i = 1; i <= n; i++) {
      doc.setPage(i); zet(7.5, "normal", GRIJS);
      doc.text(pdfT(`${titel} · Hypotheekmarkt · vertrouwelijk`), M, H - 9);
      doc.text(`pagina ${i} van ${n}`, W - M, H - 9, { align: "right" });
    }
  };
  return { doc, tekst, kop, opsom, rij, lijn, voet };
}
const datumKort = (d) => `${+d.slice(8, 10)} ${MNDK[+d.slice(5, 7) - 1]} ${d.slice(0, 4)}`;
const momentLinks = (m) => (m.label || m.datum_label || datumKort(m.datum));

// Overzicht: wat komt eraan, en per dossier kern, stand, duiding, open vragen en volgende moment
async function pdfOverzicht(lijst, kom) {
  const [jsPDF, { data: teksten }] = await Promise.all([laadJsPDF(), safe(sb.from("dossiers").select("slug,stand,betekenis,open_vragen,stand_bijgewerkt").eq("actief", true))]);
  const T = new Map((teksten || []).map((d) => [d.slug, d]));
  const p = pdfSchrijver(jsPDF), nu = vandaag();
  p.tekst("Hypotheekmarkt · Dossiers", { size: 20, stijl: "bold", kleur: INDIGO, na: 0.5 });
  p.tekst(`Stand ${lang(nu)} · ${lijst.length} ${lijst.length === 1 ? "dossier" : "dossiers"}`, { size: 10, kleur: GRIJS, na: 0.5 });
  p.tekst("Volgorde: aantal berichten plus 3 voor elk bericht van de afgelopen 7 dagen.", { size: 8.5, kleur: GRIJS, na: 3 });
  const slugs = new Set(lijst.map((d) => d.slug));
  const komend = (kom || []).filter((m) => m.dossiers && slugs.has(m.dossiers.slug)).slice(0, 14);
  if (komend.length) {
    p.kop("Wat komt eraan");
    komend.forEach((m) => p.rij(momentLinks(m), m.dossiers.titel + ":", m.titel + (m.zeker ? "" : " (datum onzeker)"), { breedte: 30 }));
    p.lijn();
  }
  lijst.forEach((d, k) => {
    const t = T.get(d.slug) || {};
    p.tekst(`${k + 1}. ${d.titel}`, { size: 13, stijl: "bold", na: 0.4 });
    p.tekst([STATUS[d.status], (d.labels || []).join(", "), `${d.n} berichten`, d.n7 ? `${d.n7} deze week` : "", d.laatste ? `laatste ${datumKort(d.laatste)}` : ""].filter(Boolean).join(" · "), { size: 8.5, kleur: GRIJS, na: 1 });
    p.tekst(d.kern, { size: 10, stijl: "italic", na: 1.5 });
    if (t.stand) { p.kop("Stand van zaken"); p.tekst(t.stand, { size: 9.5 }); }
    if (t.betekenis) { p.kop("Wat betekent het voor ons"); p.tekst(t.betekenis, { size: 9.5 }); }
    if ((t.open_vragen || []).length) { p.kop("Open vragen"); p.opsom(t.open_vragen); }
    if (d.volgende) { p.kop("Volgende moment"); p.rij(momentLinks(d.volgende), d.volgende.titel, "", { breedte: 30 }); }
    if (t.stand_bijgewerkt) p.tekst(`Stand bijgewerkt ${tijdDag(t.stand_bijgewerkt)}.`, { size: 7.5, kleur: GRIJS, na: 0.5 });
    if (k < lijst.length - 1) p.lijn();
  });
  p.voet("Dossieroverzicht");
  const top = lijst.slice(0, 5).map((d, k) => `${k + 1}. ${d.titel} (${d.n} berichten${d.n7 ? `, ${d.n7} deze week` : ""})`).join("\n");
  const kTxt = komend.slice(0, 5).map((m) => `- ${momentLinks(m)}: ${m.titel} (${m.dossiers.titel})`).join("\n");
  return {
    blob: p.doc.output("blob"), naam: `Hypotheekmarkt dossiers ${nu}.pdf`, onderwerp: `Hypotheekmarkt: dossieroverzicht ${datumKort(nu)}`,
    tekst: `Bijgaand het dossieroverzicht van de hypotheekmarkt, stand ${lang(nu)}.\n\nBovenaan:\n${top}${kTxt ? `\n\nWat komt eraan:\n${kTxt}` : ""}`,
  };
}

// Eén dossier: alles van de pagina, met de volledige verhaallijn
async function pdfDossier() {
  const jsPDF = await laadJsPDF();
  const { d, items, mom } = DOS, nu = vandaag();
  const p = pdfSchrijver(jsPDF);
  p.tekst("Hypotheekmarkt · Dossier", { size: 9, stijl: "bold", kleur: GRIJS, na: 0.5 });
  p.tekst(d.titel, { size: 20, stijl: "bold", kleur: INDIGO, na: 0.5 });
  p.tekst(d.kern, { size: 11, stijl: "italic", na: 1 });
  p.tekst([STATUS[d.status], (d.labels || []).join(", "), `${items.length} berichten`, `stand ${datumKort(nu)}`].filter(Boolean).join(" · "), { size: 8.5, kleur: GRIJS, na: 2 });
  if (d.stand) { p.kop("Stand van zaken"); p.tekst(d.stand, { size: 10 }); }
  if (d.betekenis) { p.kop("Wat betekent het voor ons"); p.tekst(d.betekenis, { size: 10 }); p.tekst("Duiding door Claude op basis van de berichten in dit dossier; geen standpunt van de organisatie.", { size: 7.5, kleur: GRIJS }); }
  if ((d.open_vragen || []).length) { p.kop("Open vragen"); p.opsom(d.open_vragen); }
  const komend = mom.filter((m) => m.datum > nu);
  if (komend.length) { p.kop("Wat komt"); komend.forEach((m) => p.rij(momentLinks(m), m.titel, `(${SOORT_M[m.soort] || ""}${m.zeker ? "" : ", datum onzeker"})`, { breedte: 30 })); }
  if ((d.spelers || []).length) { p.kop("Spelers"); p.tekst(d.spelers.join(", "), { size: 9.5 }); }
  p.lijn();
  p.kop("Verhaallijn");
  const regels = items.map((i) => ({ datum: i.nieuws_datum, i })).concat(mom.filter((m) => !m.item_id && m.datum <= nu).map((m) => ({ datum: m.datum, m })))
    .sort((a, b) => a.datum.localeCompare(b.datum));
  let maand = "";
  regels.forEach((r) => {
    const mk = r.datum.slice(0, 7);
    if (mk !== maand) { maand = mk; p.tekst(`${MND[+mk.slice(5, 7) - 1]} ${mk.slice(0, 4)}`, { size: 10, stijl: "bold", kleur: INDIGO, na: 0.8 }); }
    if (r.m) { p.rij(datumKort(r.datum), "Moment:", r.m.titel); return; }
    const i = r.i;
    p.rij(datumKort(r.datum), `[${ROL[i.rol] || ""}]${i.kop ? " " + i.kop + "." : ""}`, `${i.zin}${i.bron_naam ? ` (${i.bron_naam})` : ""}`);
  });
  p.voet(`Dossier ${d.titel}`);
  const url = `${location.origin}${location.pathname}#dossiers/${encodeURIComponent(d.slug)}`;
  return {
    blob: p.doc.output("blob"), naam: bestandsnaam(`Dossier ${d.titel} ${nu}`) + ".pdf", onderwerp: `Dossier ${d.titel} (${datumKort(nu)})`,
    tekst: `Bijgaand het dossier "${d.titel}", stand ${lang(nu)}.\n\n${d.kern}\n\n${komend[0] ? `Volgende moment: ${momentLinks(komend[0])}, ${komend[0].titel}.\n\n` : ""}Online (met inlog): ${url}`,
  };
}

function downloadBlob(blob, naam) {
  const a = document.createElement("a");
  a.href = URL.createObjectURL(blob); a.download = naam; a.style.display = "none";
  document.body.appendChild(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(a.href), 15000);
}
function openMail(onderwerp, tekst) {
  const a = document.createElement("a");
  a.href = `mailto:?subject=${encodeURIComponent(onderwerp)}&body=${encodeURIComponent(tekst)}`;
  document.body.appendChild(a); a.click(); a.remove();
}
// knop.dataset.alleen = "1": alleen downloaden, niet mailen
async function pdfKnop(knop, maak) {
  const oud = knop.textContent, alleen = knop.dataset.alleen === "1";
  knop.disabled = true; knop.textContent = "PDF maken…";
  let klaar = oud;
  try {
    const { blob, naam, onderwerp, tekst } = await maak();
    const file = !alleen && typeof File === "function" ? new File([blob], naam, { type: "application/pdf" }) : null;
    let gedeeld = false;
    if (file && navigator.canShare && navigator.canShare({ files: [file] })) {
      try { await navigator.share({ files: [file], title: onderwerp, text: tekst }); gedeeld = true; klaar = "Gedeeld ✓"; }
      catch (e) { if (e && e.name === "AbortError") { gedeeld = true; klaar = oud; } }  // zelf geannuleerd: niets meer doen
    }
    if (!gedeeld) {
      downloadBlob(blob, naam);
      if (!alleen) openMail(onderwerp, `${tekst}\n\nDe PDF "${naam}" staat in je map Downloads: voeg hem toe als bijlage.`);
      klaar = alleen ? "Gedownload ✓" : "PDF gedownload, mail geopend ✓";
    }
  } catch (e) {
    klaar = "PDF maken lukte niet";
  } finally {
    knop.disabled = false; knop.textContent = klaar;
    if (klaar !== oud) setTimeout(() => (knop.textContent = oud), 5000);
  }
}
const pdfKnoppen = () => `<button type="button" class="btn ghost" id="dPdf" title="Maak een PDF en open je mailapp">PDF mailen</button><button type="button" class="link small" id="dPdfDl" data-alleen="1">alleen PDF</button>`;
const jspdfVoorladen = () => setTimeout(() => laadJsPDF().catch(() => {}), 1200);

// ---------- LinkedIn-radar
const LI_TZ = { timeZone: "Europe/Amsterdam" };
const liDate = (ts) => { const d = new Date(ts); return `${+d.toLocaleString("nl-NL", { ...LI_TZ, day: "numeric" })}/${+d.toLocaleString("nl-NL", { ...LI_TZ, month: "numeric" })}`; };
const liTime = (ts) => new Date(ts).toLocaleTimeString("nl-NL", { ...LI_TZ, hour: "2-digit", minute: "2-digit" });
const liDay = (ts) => new Date(ts).toLocaleDateString("sv-SE", LI_TZ); // JJJJ-MM-DD in Nederlandse tijd
const initials = (n) => String(n || "?").split(/\s+/).filter((w) => /^[A-ZÀ-Ý]/.test(w)).map((w) => w[0]).slice(0, 2).join("") || "?";
const dots = (r) => `<span class="rel" title="Relevantie ${r} van 3"><span aria-hidden="true">${"●".repeat(r)}${"○".repeat(3 - r)}</span><span class="sr">relevantie ${r} van 3</span></span>`;

function liItem(p, opts = {}) {
  const u = safeUrl(p.post_url);
  const link = u ? `<a href="${esc(u)}" target="_blank" rel="noopener noreferrer">${p.gevonden_via === "media" ? esc(p.bron_naam || "bron") : "Bekijk op LinkedIn"}</a>` : "";
  const when = p.datum_bron === "activity_id" ? `geplaatst ${liDate(p.post_datum)} ${liTime(p.post_datum)}` : p.gevonden_via === "media" ? `artikel ${liDate(p.post_datum)}` : `geplaatst ${liDate(p.post_datum)}`;
  const found = p.gevonden_op && p.gevonden_op !== liDay(p.post_datum) ? `gevonden ${dm(p.gevonden_op)}` : "";
  const via = (p.gevonden_via === "media" ? `<span class="tag" title="Uitspraak uit de media; de LinkedIn-post zelf had geen vaststelbare datum">media</span>` : "")
    + (p.laat ? ` <span class="tag" title="Geplaatst vóór deze week, maar pas na de vorige weekmail gevonden">eerder geplaatst, deze week gevonden</span>` : "");
  const head = `<span class="av" aria-hidden="true">${esc(initials(p.auteur))}</span><span>${esc(p.auteur)}${p.functie ? ` <span class="fn">· ${esc(p.functie)}</span>` : ""}</span>`;
  return item({ head, labels: p.labels, text: p.kern, sub: p.waarom ? `<b>Waarom relevant:</b> ${esc(p.waarom)}` : "", m: meta(dots(p.relevantie), pills(p.labels), opts.thema !== false && p.thema ? esc(p.thema) : "", esc(when), found, via, link), cls: "li" });
}

async function liAccounts() {
  if (liCache && Date.now() - liCache.t < CACHE_MS) return liCache;
  const { data, error } = await sb.from("linkedin_accounts").select("id,soort,naam,bedrijf,functie,linkedin_url,prioriteit,actief,laatste_post,opmerking,functie_peil,functie_bron").eq("actief", true).order("prioriteit").order("naam");
  if (error) throw error;
  liCache = { t: Date.now(), accounts: data };
  return liCache;
}

async function linkedinView() {
  const my = rid;
  $("#kicker").textContent = "LinkedIn-radar"; $("#sub").innerHTML = ""; loading();
  let accounts, run;
  try {
    [{ accounts }, { data: run }] = await Promise.all([liAccounts(), sb.from("linkedin_runs").select("datum,toegevoegd,overgeslagen,created_at").order("created_at", { ascending: false }).limit(1)]);
  } catch (e) { if (my === rid) fail(e); return; }
  if (my !== rid) return;
  const groups = groupBy(accounts, "bedrijf").sort((a, b) => Math.min(...a[1].map((x) => x.prioriteit)) - Math.min(...b[1].map((x) => x.prioriteit)) || a[0].localeCompare(b[0]));
  const last = run && run[0];
  $("#sub").innerHTML = last ? `laatste run ${esc(dmy(last.datum))}<span class="lang"><br>${last.toegevoegd} nieuw</span>` : "nog geen run";
  main.innerHTML = `<div class="bar">
    <select id="lb" aria-label="Bedrijf"><option value="">Alle bedrijven</option>${groups.map(([g]) => `<option>${esc(g)}</option>`).join("")}</select>
    <select id="lw" aria-label="Wie"><option value="">Iedereen</option><option value="persoon">Alleen bestuurders</option><option value="bedrijf">Alleen bedrijfspagina's</option></select>
    <select id="ll" aria-label="Label"><option value="">Alle labels</option><option>Hypo</option><option>Digi</option><option>Board</option></select>
    <select id="lp" aria-label="Periode"><option value="7">Laatste 7 dagen</option><option value="30">Laatste 30 dagen</option><option value="90" selected>Laatste 90 dagen</option><option value="0">Alles</option></select>
    <input type="search" id="lq" aria-label="Zoeken in LinkedIn-posts" placeholder="Zoek in posts…" class="fill">
  </div><div class="layout"><aside class="side" aria-label="Volglijst" id="lside"></aside><section class="mainp" id="lres" aria-live="polite"></section></div>`;
  const kind = new Map(accounts.map((a) => [a.id, a.soort]));
  let rq = 0;
  const run2 = async () => {
    const mine = ++rq;
    $("#lres").innerHTML = `<div class="empty">Laden…</div>`;
    let q = sb.from("linkedin_posts").select("*").order("post_datum", { ascending: false }).limit(300);
    const n = +$("#lp").value;
    if (n) q = q.gte("post_datum", new Date(Date.now() - n * 864e5).toISOString());
    if ($("#lb").value) q = q.eq("bedrijf", $("#lb").value);
    if ($("#ll").value) q = q.contains("labels", [$("#ll").value]);
    const terms = $("#lq").value.replace(/[%,()\\]/g, " ").split(/\s+/).filter(Boolean).slice(0, 6);
    terms.forEach((w) => { q = q.or(`kern.ilike.%${w}%,auteur.ilike.%${w}%,waarom.ilike.%${w}%,thema.ilike.%${w}%`); });
    const { data, error } = await q;
    if (mine !== rq || my !== rid) return;
    if (error) return ($("#lres").innerHTML = `<div class="empty">Fout: ${esc(error.message)}</div>`);
    const wie = $("#lw").value;
    const posts = wie ? data.filter((p) => (kind.get(p.account_id) || (p.account_id ? "" : "persoon")) === wie) : data;
    $("#lside").innerHTML = liSide(groups, posts, n, last);
    if (!posts.length) {
      $("#lres").innerHTML = `<div class="empty">Geen LinkedIn-posts in deze selectie.<br><span class="small">De radar neemt alleen posts op waarvan de plaatsingsdatum vaststaat. Kies een langere periode of een ander bedrijf.</span></div>`;
      return;
    }
    $("#lres").innerHTML = groupBy(posts.map((p) => ({ ...p, _dag: liDay(p.post_datum) })), "_dag")
      .map(([d, ps]) => `<div class="hit-date">${esc(lang(d))}</div><div class="block flat-first">${ps.map((p) => liItem(p)).join("")}</div>`).join("")
      + `<div class="foot">Bron: openbare LinkedIn-posts die via zoekmachines vindbaar zijn, en uitspraken van gevolgde bestuurders in de media. De samenvatting is in eigen woorden; open de link voor de volledige post. Een post verschijnt pas als de plaatsingsdatum vaststaat (uit de postlink zelf of uit het artikel), soms enkele dagen na plaatsing.</div>`;
  };
  ["lb", "lw", "ll", "lp"].forEach((id) => ($("#" + id).onchange = run2));
  $("#lq").addEventListener("keydown", (e) => { if (e.key === "Enter") run2(); });
  $("#lq").addEventListener("search", run2);
  run2();
}

function liSide(groups, posts, n, last) {
  const cnt = {}; posts.forEach((p) => (cnt[p.bedrijf || "?"] = (cnt[p.bedrijf || "?"] || 0) + 1));
  const max = Math.max(1, ...Object.values(cnt));
  const bars = groups.filter(([g]) => cnt[g]).map(([g]) => `<div class="lbar"><span class="lbn">${esc(g)}</span><span class="lbt"><span style="width:${Math.round((cnt[g] / max) * 100)}%"></span></span><span class="lbc">${cnt[g]}</span></div>`).join("");
  const SIGNAAL = /signaal|controleren|wissel|vertrok|vertrek|niet meer|in de gaten/i;
  const vl = groups.map(([g, as]) => `<div class="lg"><div class="lgh">${esc(g)}</div>` + [...as].sort((a, b) => (a.soort === "bedrijf" ? 0 : 1) - (b.soort === "bedrijf" ? 0 : 1) || a.prioriteit - b.prioriteit || a.naam.localeCompare(b.naam)).map((a) => {
    const nm = safeUrl(a.linkedin_url) ? `<a href="${esc(a.linkedin_url)}" target="_blank" rel="noopener noreferrer">${esc(a.naam)}</a>` : esc(a.naam);
    const sig = a.opmerking && SIGNAAL.test(a.opmerking);
    const warn = sig ? ` <span class="warn" title="${esc(a.opmerking)}" aria-label="Let op: ${esc(a.opmerking)}">!</span>` : "";
    const note = a.opmerking && !sig ? `<div class="small"><i>${esc(a.opmerking)}</i></div>` : "";
    return `<div class="la${a.soort === "bedrijf" ? " co" : ""}">${nm}${warn}${a.functie ? `<div class="small">${esc(a.functie)}</div>` : ""}${note}${a.laatste_post ? `<div class="small">laatste post ${esc(dm(a.laatste_post))}</div>` : ""}</div>`;
  }).join("") + `</div>`).join("");
  return `<div class="sh">Activiteit ${n ? `${n} dagen` : "totaal"}</div>${bars || `<div class="small">Geen posts in deze periode.</div>`}`
    + `<details class="more"${smal() ? "" : " open"}><summary>Volglijst (${groups.reduce((t, [, a]) => t + a.length, 0)} accounts)</summary>`
    + `<div class="sh">Volglijst</div><div class="small" style="margin-bottom:6px">${groups.reduce((t, [, a]) => t + a.length, 0)} accounts. Een <span class="warn">!</span> is een signaal om te controleren (bijv. een mogelijke functiewissel); beweeg erover voor uitleg.</div>${vl}`
    + (last ? `<div class="sh">Laatste run</div><div class="small">${esc(dmy(last.datum))}: ${last.toegevoegd} nieuw, ${last.overgeslagen} overgeslagen.</div>` : "")
    + `</details>`;
}

// ---------- zoeken (volledige tekst in de database, treffers gemarkeerd)
const hl = (s, terms) => {
  let h = esc(s);
  terms.forEach((t) => { const e = esc(t).replace(/[.*+?^${}()|[\]\\]/g, "\\$&"); if (e.length >= 2) h = h.replace(new RegExp(`(${e})`, "gi"), "<mark>$1</mark>"); });
  return h;
};
async function zoekView(q) {
  const my = rid;
  $("#kicker").textContent = "Zoeken"; $("#sub").innerHTML = "";
  $("#zoekQ").value = q;
  if (q.length < 2) { main.innerHTML = `<div class="empty">Typ minstens twee tekens in het zoekveld.</div>`; return; }
  loading();
  const { data, error } = await sb.rpc("zoek_items", { p_q: q, p_n: 80 });
  if (my !== rid) return;
  if (error) return fail(error);
  // Woordstammen markeren: "aflossingsvrij" vindt ook "aflossingsvrije"
  const terms = q.replace(/["()]/g, " ").split(/\s+/).filter((w) => w.length >= 2 && !/^(or|of|en|-.*)$/i.test(w)).map((w) => (w.length > 6 ? w.slice(0, w.length - 2) : w));
  ctxTermen = terms;
  if (!data.length) { main.innerHTML = `<div class="empty">Niets gevonden voor “${esc(q)}”.<br><span class="small">Probeer een ander woord, of gebruik het <a href="#archief">archief</a> met filters.</span></div>`; return; }
  const seen = new Set();
  main.innerHTML = `<div class="wrap"><div class="small">${data.length} berichten${data.length === 80 ? " (eerste 80)" : ""} voor “${esc(q)}” · nieuwste eerst · <a href="#archief">verfijn in het archief</a></div>` + data.map((i) => {
    const key = i.soort + i.datum; let head = "";
    if (!seen.has(key)) { seen.add(key); head = `<div class="hit-date"><a href="#${esc(i.soort)}/${esc(i.datum)}">${esc(lang(i.datum))} · ${i.soort === "week" ? "weekoverzicht" : "dagoverzicht"}</a></div>`; }
    const sub = i.waarom ? `<b>Waarom relevant:</b> ${hl(i.waarom, terms)}` : i.impact ? `<b>Impact:</b> ${hl(i.impact, terms)}` : "";
    return head + `<div class="block flat-first"><div class="item"><div class="hd"><a href="#${esc(i.soort)}/${esc(i.datum)}/i${esc(i.id)}">${i.kop ? hl(i.kop, terms) : esc(i.categorie || i.sectie)}</a></div>${hl(i.zin, terms)}${sub ? `<div class="why">${sub}</div>` : ""}${meta(esc(i.categorie || i.sectie), pills(i.labels), i.nieuws_datum ? `nieuws ${esc(dmy(i.nieuws_datum))}` : "", src(i.bron_naam, i.bron_url))}${ctxPlek(i.bron_url)}</div></div>`;
  }).join("") + `</div>`;
}

// ---------- archief
async function archiefView() {
  const my = rid;
  $("#kicker").textContent = "Archief"; $("#sub").innerHTML = "";
  if (!catCache) {
    loading();
    const { data: cats } = await sb.from("items").select("categorie").not("categorie", "is", null).limit(2000);
    if (cats) catCache = [...new Set(cats.map((c) => c.categorie))].sort();
  }
  if (my !== rid) return;
  const catList = catCache || [];
  main.innerHTML = `<div class="bar">
    <input type="search" id="q" aria-label="Zoeken in nieuws" placeholder="Zoeken in nieuws…" class="fill">
    <select id="lab" aria-label="Label"><option value="">Alle labels</option><option>Hypo</option><option>Digi</option><option>Board</option></select>
    <select id="sec" aria-label="Soort"><option value="">Alle soorten</option><option value="top">Top</option><option value="nieuws">Nieuws</option><option value="toezicht">Toezicht</option><option value="bedrijf">Bedrijven</option></select>
    <select id="cat" aria-label="Categorie"><option value="">Alle categorieën</option>${catList.map((c) => `<option>${esc(c)}</option>`).join("")}</select>
    <input type="date" id="van" title="Nieuws vanaf" aria-label="Nieuws vanaf"><input type="date" id="tot" title="Nieuws tot en met" aria-label="Nieuws tot en met">
    <button class="btn" id="go">Zoek</button></div><div class="wrap" id="res" aria-live="polite"></div>`;
  let rq = 0;
  const run = async () => {
    const mine = ++rq;
    $("#res").innerHTML = `<div class="empty">Laden…</div>`;
    let q = sb.from("items").select("id,sectie,categorie,kop,zin,waarom,impact,labels,bron_naam,bron_url,nieuws_datum,editions!inner(datum,soort)").order("nieuws_datum", { ascending: false }).order("created_at", { ascending: false }).limit(300);
    // Elk woord moet voorkomen (in zin, kop of categorie); speciale tekens worden gestript voor de .or()-filter.
    const terms = $("#q").value.replace(/[%,()\\]/g, " ").split(/\s+/).filter(Boolean).slice(0, 6);
    terms.forEach((w) => { q = q.or(`zin.ilike.%${w}%,kop.ilike.%${w}%,categorie.ilike.%${w}%`); });
    if ($("#lab").value) q = q.contains("labels", [$("#lab").value]);
    if ($("#sec").value) q = q.eq("sectie", $("#sec").value);
    if ($("#cat").value) q = q.eq("categorie", $("#cat").value);
    if ($("#van").value) q = q.gte("nieuws_datum", $("#van").value);
    if ($("#tot").value) q = q.lte("nieuws_datum", $("#tot").value);
    const { data, error } = await q;
    if (mine !== rq || my !== rid) return;
    if (error) return ($("#res").innerHTML = `<div class="empty">Fout: ${esc(error.message)}</div>`);
    if (!data.length) return ($("#res").innerHTML = `<div class="empty">Niets gevonden.</div>`);
    data.sort((a, b) => b.editions.datum.localeCompare(a.editions.datum));
    const seen = new Set();
    $("#res").innerHTML = `<div class="small">${data.length} resultaten${data.length === 300 ? " (eerste 300; verfijn je zoekopdracht)" : ""}</div>` + data.map((i) => {
      const key = i.editions.soort + i.editions.datum; let head = "";
      if (!seen.has(key)) { seen.add(key); head = `<div class="hit-date"><a href="#${i.editions.soort}/${i.editions.datum}">${esc(lang(i.editions.datum))} · ${i.editions.soort === "week" ? "weekoverzicht" : "dagoverzicht"}</a></div>`; }
      return head + `<div class="block flat-first">${item({ head: i.kop ? `<a href="#${i.editions.soort}/${i.editions.datum}/i${esc(i.id)}">${esc(i.kop)}</a>` : "", text: i.zin, sub: i.waarom ? `<b>Waarom relevant:</b> ${esc(i.waarom)}` : i.impact ? `<b>Impact:</b> ${esc(i.impact)}` : "", m: meta(esc(i.categorie || i.sectie), pills(i.labels), `nieuws ${esc(dmy(i.nieuws_datum))}`, src(i.bron_naam, i.bron_url)), url: i.bron_url })}</div>`;
    }).join("");
  };
  $("#go").onclick = run; $("#q").addEventListener("keydown", (e) => { if (e.key === "Enter") run(); });
  ["lab", "sec", "cat", "van", "tot"].forEach((id) => ($("#" + id).onchange = run));
  run();
}

// ---------- Rentes: peloton, rentewijzigingen, wie beweegt eerst en de grafieken (sinds 7-12-2026 één tabblad)
const CH = {}; let chSeq = 0; // per grafiek: schaalfuncties en data voor de hover
const KLEUR = ["#4F46E5", "#16A34A", "#D97706", "#0EA5E9", "#DB2777", "#64748B", "#7C3AED", "#B45309"];

// Rentewijzigingen: matrix uit de tarieven; zonder tarieven (vóór 23-11) de tekstlijst van de run. Plus het laatste vooruitzicht.
function renteBlok(mx, soort, eds, datum) {
  const m = matrix(mx);
  const keuze = `<label class="small mx-cmp">vergelijk met <select id="mxSoort">${[["dag", "de vorige stand"], ["week", "een week eerder"]].map(([v, t]) => `<option value="${v}"${v === soort ? " selected" : ""}>${t}</option>`).join("")}</select></label>`;
  let body;
  if (m) body = `<div class="item"><div class="mx-kop"><span>${m.kop}</span>${keuze}</div>${m.tabel}</div>`;
  else {
    const dagEd = (eds || []).find((e) => e.soort === "dag" && e.datum === datum);
    const rw = (dagEd && dagEd.rente_wijzigingen) || [];
    body = `<div class="item"><div class="mx-kop"><span class="small">Geen tariefmetingen om mee te vergelijken${rw.length ? "; hieronder de wijzigingen uit het dagoverzicht" : ""}.</span>${keuze}</div></div>`
      + rw.map((r) => item({ lead: `<span class="${nameCls(r.verstrekker)}">${esc(r.verstrekker)}</span>` + arrow(r.richting), text: r.tekst, m: meta(esc(r.datum)) })).join("")
      || "";
  }
  const vzEd = (eds || []).find((e) => e.vooruitzicht && e.vooruitzicht.tekst);
  if (vzEd) {
    const vz = vzEd.vooruitzicht;
    body += item({ text: vz.tekst, m: meta(vz.bron ? src(vz.bron[0], vz.bron[1]) : "", vzEd.datum !== datum ? `uit het ${vzEd.soort === "week" ? "weekoverzicht" : "dagoverzicht"} van ${esc(kort(vzEd.datum))}` : "") });
  }
  return `<div class="bh">Rentewijzigingen${m ? `<span class="badge">${m.n}</span>` : ""}</div>${body}`;
}

async function rentesView(arg) {
  const my = rid;
  $("#kicker").textContent = "Rentes"; loading();
  const vandaag = dagVan(Date.now());
  const datum = /^\d{4}-\d{2}-\d{2}$/.test(arg || "") ? arg : vandaag;
  const pag = pref.get("pelPagina", "nhg_10"), terug = pref.get("pelTerug", 7), mxS = pref.get("mxSoort", "dag");
  const [{ data: list }, { data: pel }, { data: mx }, { data: eds }, { data, error }] = await Promise.all([
    safe(editionList("dag")),
    safe(sb.rpc("peloton", { p_datum: datum, p_pagina: pag, p_terug: terug })),
    safe(sb.rpc("rente_matrix", { p_datum: datum, p_soort: mxS })),
    safe(sb.from("editions").select("datum,soort,vooruitzicht,rente_wijzigingen").lte("datum", datum).order("datum", { ascending: false }).limit(10)),
    sb.from("kerncijfers").select("datum,rente10_ltv100,swap10,marge_bp,top5_nhg,verouderd").order("datum"),
    eigenLabels(),
  ]);
  if (my !== rid) return;
  if (error) return fail(error);
  $("#sub").innerHTML = `<span class="kort">${esc(kort(datum))}</span><span class="lang">stand ${esc(lang(datum))}</span>`;
  // Datumkeuze: vandaag plus de datums van de dagoverzichten (tarieven worden ook in het weekend gemeten)
  const datums = [...new Set([vandaag, datum, ...(list || []).map((x) => x.datum)])].sort().reverse();
  const idx = datums.indexOf(datum);
  main.innerHTML = `<div class="bar rbar">
      <button class="btn ghost nav" id="nw" ${idx + 1 >= datums.length ? "disabled" : ""} aria-label="Eerdere datum"><span aria-hidden="true">←</span><span class="lt"> Eerder</span></button>
      <select id="rDat" aria-label="Kies datum">${datums.map((d) => `<option value="${d}"${d === datum ? " selected" : ""}>${esc(d === vandaag ? `vandaag, ${lang(d)}` : lang(d))}</option>`).join("")}</select>
      <button class="btn ghost nav" id="nx" ${idx <= 0 ? "disabled" : ""} aria-label="Latere datum"><span class="lt">Later </span><span aria-hidden="true">→</span></button>
      <span class="grow"></span>
      <span class="rbar-s"><span class="small rbar-l">Scenario</span><div class="seg" role="group" aria-label="Scenario voor peloton, wie beweegt eerst en tarief per aanbieder">${PAGS.map((x) => `<button type="button" data-pag="${x}" aria-pressed="${x === pag}">${PAG[x]}</button>`).join("")}</div></span>
    </div>
    ${pelotonKader(pel, terug)}
    <div class="wrap">
      <div class="block rente" id="rwBlok">${renteBlok(mx, mxS, eds, datum)}</div>
      <div class="chart wide golfbox" id="golfbox"><h3>Wie beweegt eerst</h3>
        <div class="tctl"><select id="gdag" aria-label="Periode">${[14, 30, 60].map((n) => `<option value="${n}"${n === pref.get("golfDagen", 30) ? " selected" : ""}>Laatste ${n} dagen</option>`).join("")}</select>
        <span class="small">Tariefstap per aanbieder per dag in het gekozen scenario; voorlopers boven, swap erboven.</span></div><div id="golfg"><div class="small">Laden…</div></div></div>
      <div class="rkop"><h3>Kerncijfers</h3><select id="rng" aria-label="Periode"><option value="30">Laatste 30 dagen</option><option value="90" selected>Laatste 90 dagen</option><option value="365">Laatste jaar</option><option value="0">Alles</option></select></div>
      <div class="charts" id="ch">${data.length ? "" : `<div class="small">Nog geen kerncijfers in de database.</div>`}</div>
      <div class="chart wide" id="tarbox"><h3>Tarief per aanbieder</h3>
        <div class="tctl"><span class="small" id="tinfo"></span></div>
        <div id="tnames" class="tnames" role="group" aria-label="Aanbieders"></div><div id="tchart"></div></div>
    </div>`;
  $("#rDat").onchange = (e) => (location.hash = `#rentes/${e.target.value}`);
  $("#nw").onclick = () => (location.hash = `#rentes/${datums[idx + 1]}`);
  $("#nx").onclick = () => (location.hash = `#rentes/${datums[idx - 1]}`);
  const mxSel = () => {
    const s = $("#mxSoort"); if (!s) return;
    s.onchange = async () => {
      pref.set("mxSoort", s.value);
      const { data: nm } = await safe(sb.rpc("rente_matrix", { p_datum: datum, p_soort: s.value }));
      if (my !== rid) return;
      $("#rwBlok").innerHTML = renteBlok(nm, s.value, eds, datum); mxSel();
    };
  };
  mxSel();
  const ch = $("#ch");
  const draw = () => {
    if (!data.length) return;
    for (const k in CH) if (!k.startsWith("t")) delete CH[k];
    const n = +$("#rng").value;
    const cut = n ? iso(new Date(Date.now() - n * 864e5)) : "";
    const rows = data.filter((r) => r.datum >= cut);
    const avg5 = (l) => (Array.isArray(l) && l.length ? l.reduce((a, x) => a + +x[1], 0) / l.length : null);
    const pts = (f, veld) => rows.filter((r) => f(r) != null && !(veld && (r.verouderd || []).includes(veld))).map((r) => ({ x: r.datum, y: +f(r) }));
    const overgeslagen = rows.filter((r) => (r.verouderd || []).includes("top5_nhg")).length;
    ch.innerHTML = [
      chart("Hypotheekrente 10j (100% LTV), %", [["Hypotheekrente", pts((r) => r.rente10_ltv100), "#4F46E5"]], 2),
      chart("Swaprente 10j, %", [["Swaprente", pts((r) => r.swap10), "#0EA5E9"]], 2),
      chart("Rentemarge, bp", [["Marge", pts((r) => r.marge_bp), "#D97706"]], 0),
      chart("Gemiddelde 5 laagste tarieven met NHG, 10j (%)", [["Top 5 NHG", pts((r) => avg5(r.top5_nhg), "top5_nhg"), "#16A34A"]], 2, null,
        overgeslagen ? `${overgeslagen} ${overgeslagen === 1 ? "dag" : "dagen"} overgeslagen: de bronpagina was die dag verouderd.` : ""),
    ].join("");
  };
  // Tarief per aanbieder uit de tariefdatabase (sinds 23-11-2026)
  let tdata = [], tsel = null;
  const tdraw = () => {
    const names = [...new Set(tdata.map((r) => r.naam))].sort((a, b) => a.localeCompare(b));
    if (!tsel) {
      const laatste = tdata.length ? tdata[tdata.length - 1].datum : null;
      const beste = tdata.filter((r) => r.datum === laatste).sort((a, b) => a.tarief - b.tarief)[0];
      tsel = new Set(pref.get("grafiekNamen", null) || [...names.filter((x) => labelCache && labelCache.has(x)), beste && beste.naam].filter(Boolean));
    }
    $("#tnames").innerHTML = names.map((x) => `<label class="tn ${nameCls(x)}"><input type="checkbox" value="${esc(x)}" ${tsel.has(x) ? "checked" : ""}> ${esc(x)}</label>`).join("");
    $("#tnames").querySelectorAll("input").forEach((c) => (c.onchange = () => {
      if (c.checked && tsel.size >= 8) { c.checked = false; $("#tinfo").textContent = "Maximaal 8 aanbieders tegelijk."; return; }
      c.checked ? tsel.add(c.value) : tsel.delete(c.value);
      pref.set("grafiekNamen", [...tsel]); tdraw();
    }));
    const series = [...tsel].filter((x) => names.includes(x)).map((x, i) => [x, tdata.filter((r) => r.naam === x).map((r) => ({ x: r.datum, y: +r.tarief })), KLEUR[i % KLEUR.length]]);
    $("#tchart").innerHTML = series.length ? chart("", series, 2, null, "", "t", Math.max(340, Math.min(960, $("#tchart").clientWidth || 640))) : `<div class="small">Kies een of meer aanbieders.</div>`;
    $("#tinfo").textContent = tdata.length ? `Laagste reguliere tarief per aanbieder (Moneywise), ${dm(tdata[0].datum)} t/m ${dm(tdata[tdata.length - 1].datum)}.` : "";
  };
  const tload = async () => {
    const p = pref.get("pelPagina", "nhg_10");
    $("#tchart").innerHTML = `<div class="small">Laden…</div>`;
    const { data: td, error: te } = await safe(sb.from("tarief_dag").select("datum,naam,tarief").eq("pagina", p).order("datum").limit(2000));
    if (my !== rid) return;
    if (te || !td) { $("#tchart").innerHTML = `<div class="small">Tarieven niet beschikbaar.</div>`; return; }
    tdata = td; tdraw();
  };
  // Hover/aanraken: cursorlijn, punten en een tekstballon met de waarden op die datum.
  const wrap = main.querySelector(".wrap");
  const hide = (c) => { c.querySelectorAll(".cur,.dot").forEach((o) => o.setAttribute("visibility", "hidden")); const t = c.querySelector(".tip"); if (t) t.hidden = true; };
  const move = (e) => {
    const c = e.target.closest && e.target.closest(".chart[data-c]");
    wrap.querySelectorAll(".chart[data-c]").forEach((o) => o !== c && hide(o));
    const m = c && CH[c.dataset.c]; if (!m) return;
    const svg = c.querySelector("svg"), r = svg.getBoundingClientRect();
    const t = m.x0 + (((e.clientX - r.left) * (m.W / r.width) - m.L) / (m.W - m.L - m.R)) * (m.x1 - m.x0);
    let best = null, bd = Infinity;
    m.series.forEach(([, p]) => p.forEach((q) => { const d = Math.abs(dObj(q.x).getTime() - t); if (d < bd) { bd = d; best = q.x; } }));
    if (!best) return hide(c);
    const bx = m.X(dObj(best).getTime());
    const cur = c.querySelector(".cur"); cur.setAttribute("x1", bx); cur.setAttribute("x2", bx); cur.setAttribute("visibility", "visible");
    const dts = c.querySelectorAll(".dot"); let lines = "";
    m.series.forEach(([n, p, col], i) => {
      const q = p.find((z) => z.x === best);
      if (!q) return dts[i].setAttribute("visibility", "hidden");
      dts[i].setAttribute("cx", bx); dts[i].setAttribute("cy", m.Y(q.y)); dts[i].setAttribute("visibility", "visible");
      lines += `<div><span style="color:${col}">●</span> ${esc(n)}: <b>${m.fmt(q.y)}</b></div>`;
    });
    const tip = c.querySelector(".tip");
    tip.innerHTML = `<div class="small">${esc(lang(best))}</div>${lines}`; tip.hidden = false;
    const w = tip.offsetWidth;
    tip.style.left = Math.max(4, Math.min(svg.offsetLeft + bx * (r.width / m.W) - w / 2, c.clientWidth - w - 4)) + "px";
    tip.style.top = svg.offsetTop + 4 + "px";
  };
  wrap.onpointermove = move; wrap.onpointerdown = move;
  wrap.onpointerleave = () => wrap.querySelectorAll(".chart[data-c]").forEach(hide);
  $("#rng").onchange = draw; draw();
  const gload = async () => {
    $("#golfg").innerHTML = `<div class="small">Laden…</div>`;
    const { data: gd } = await safe(sb.rpc("tarief_golven", { p_tot: datum, p_dagen: +$("#gdag").value, p_pagina: pref.get("pelPagina", "nhg_10") }));
    if (my !== rid) return;
    $("#golfg").innerHTML = golvenHtml(gd) || `<div class="small">Nog geen tariefreeks voor dit scenario.</div>`;
  };
  $("#gdag").onchange = () => { pref.set("golfDagen", +$("#gdag").value); gload(); };
  // Eén scenariokeuze voor het hele tabblad
  pelotonStart(pel, datum, my, () => { gload(); tsel = null; tload(); });
  gload();
  tload();
}
function chart(title, series, dec, ref, note, prefix, breed) {
  const all = series.flatMap((s) => s[1]);
  if (all.length < 2) return `<div class="chart"><h3>${esc(title)}</h3><div class="small">Te weinig datapunten voor een grafiek.</div></div>`;
  const W = breed || 460, H = breed ? Math.max(240, Math.round(breed * 0.32)) : 250, L = 46, R = 12, T = 12, B = 28;
  const xs = all.map((p) => dObj(p.x).getTime()); const x0 = Math.min(...xs), x1 = Math.max(...xs);
  const ys = all.map((p) => p.y); if (ref != null) ys.push(ref);
  let y0 = Math.min(...ys), y1 = Math.max(...ys); const pad = (y1 - y0) * 0.1 || (dec ? 0.05 : 1); y0 -= pad; y1 += pad;
  const X = (t) => L + ((t - x0) / (x1 - x0 || 1)) * (W - L - R), Y = (v) => T + (1 - (v - y0) / (y1 - y0)) * (H - T - B);
  const fmt = (v) => (dec ? v.toFixed(dec).replace(".", ",") : Math.round(v));
  const id = (prefix || "c") + chSeq++;
  CH[id] = { series, X, Y, x0, x1, W, L, R, fmt };
  let g = "";
  for (let i = 0; i <= 4; i++) { const v = y0 + ((y1 - y0) * i) / 4, y = Y(v); g += `<line x1="${L}" x2="${W - R}" y1="${y}" y2="${y}" stroke="#E2E8F0"/><text x="${L - 6}" y="${y + 4}" text-anchor="end" font-size="11" fill="#64748B">${fmt(v)}</text>`; }
  for (let i = 0; i <= 3; i++) { const t = x0 + ((x1 - x0) * i) / 3; g += `<text x="${X(t)}" y="${H - 8}" text-anchor="middle" font-size="11" fill="#64748B">${dm(iso(new Date(t)))}</text>`; }
  if (ref != null) g += `<line x1="${L}" x2="${W - R}" y1="${Y(ref)}" y2="${Y(ref)}" stroke="#D97706" stroke-dasharray="4 4"/>`;
  const lines = series.map(([, p, c]) => p.length ? `<polyline fill="none" stroke="${c}" stroke-width="2" points="${p.map((q) => `${X(dObj(q.x).getTime())},${Y(q.y)}`).join(" ")}"/>` : "").join("");
  const hover = `<line class="cur" x1="0" x2="0" y1="${T}" y2="${H - B}" stroke="#94A3B8" visibility="hidden"/>` + series.map(([, , c]) => `<circle class="dot" r="4" fill="${c}" stroke="#fff" stroke-width="1.5" visibility="hidden"/>`).join("");
  const legend = series.map(([n, , c]) => `<span style="color:${c};font-weight:bold;margin-right:12px">● ${esc(n)}</span>`).join("");
  return `<div class="chart" data-c="${id}">${title ? `<h3>${esc(title)}</h3>` : ""}<div class="small">${legend}</div><svg viewBox="0 0 ${W} ${H}" role="img" aria-label="${esc(title || series.map((s) => s[0]).join(", "))}">${g}${lines}${hover}</svg><div class="tip" hidden></div>${note ? `<div class="small">${esc(note)}</div>` : ""}</div>`;
}

boot();
})();
