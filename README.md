# Hypotheekmarkt

Privé nieuwsoverzicht van de Nederlandse hypotheekmarkt. Drie onderdelen, één repo.

```
Geplande taken (Claude)  ──schrijven──▶  Supabase (data)  ◀──lezen──  Website (deze repo)
```

| Onderdeel | Waar | In deze repo |
|---|---|---|
| Website | statische bestanden, leest live uit Supabase na inloggen | `index.html`, `app.js`, `style.css`, `config.js`, `vendor/` (supabase-js, zelf gehost), `test/` (visuele test) |
| Database | Supabase-project `Hypotheeknieuwsdatabase` (`bxxoimlsvkpauatfxuqz`, eu-west-1) | `supabase/schema.sql`, `supabase/functions.sql`, `supabase/ontdubbeling.sql`, `supabase/bronnen_blokkades.sql`, `supabase/feeds.sql`, `supabase/pagina.sql`, `supabase/tarieven.sql`, `supabase/runs.sql`, `supabase/mail.sql`, `supabase/linkedin.sql`, `supabase/vangnet.sql`, `supabase/filter_verdacht.sql`, `supabase/kerncijfers_db.sql`, `supabase/voorkant.sql`, `supabase/peloton.sql`, `supabase/rechten.sql`, `supabase/dossiers.sql` |
| Dagelijkse runs | Geplande taken in Claude | `runs/*.md` (kopie van elke prompt) |

## Geplande taken

| Tijd (Europe/Amsterdam) | Taak | Bestand |
|---|---|---|
| elk uur :50 (UTC) | Database (pg_cron): `feeds_ophalen()` haalt alle RSS-feeds op in `feed_ruw` | `supabase/feeds.sql` |
| elk uur :53 (UTC) | Database (pg_cron): `artikelen_ophalen()` leest AMweb en Kifid (nieuwe artikelen naar `feed_ruw`) en de artikelpagina's van onbeoordeelde feeditems (naar `pagina_cache`); de runs lezen pagina's met `pagina_lezen()` in plaats van WebFetch | `supabase/pagina.sql` |
| dagelijks 05:40, 11:40, 16:40 (UTC) | Database (pg_cron): `tarieven_ophalen()` leest de vier Moneywise-pagina's en BlueGamma, legt elke meting vast (`tarief_ophaal`, `tarief_reeks`, `swap_reeks`) en slaat op werkdagen de ochtendmeting op als dagstand in `tarieven` | `supabase/peloton.sql` |
| ma en do 06:40 | LinkedIn-radar: posts van de volglijst (bedrijven en bestuurders), 14 dagen terug | `runs/linkedinrun.md` |
| ma–vr 06:55 | Feedrun: beoordeelt de onverwerkte feeditems uit `feed_ruw` en leest de nieuwspagina's | `runs/feedrun.md` |
| ma–vr 07:10 | Dagrun: onderzoek door 6 subagents, kerncijfers, tarieven, top 3 | `runs/dagrun-onderzoek.md` |
| vr 09:00 | Weekoverzicht, opgebouwd uit de dagedities | `runs/weekoverzicht.md` |
| ma–vr 09:30 | Controle (alleen lezen, vrijdag ook weekedite, feeds en feedrun, LinkedIn op ma en do), meldt OK, LET OP of ALARM | `runs/controle-dagrun.md` |
| vr 10:00 | Weekmail: weekoverzicht als HTML-nieuwsbrief in de mailbody naar guido.hendrikx2@achmea.nl | `runs/weekmail.md` |

De prompts in `runs/` zijn kopieën. De geplande taak zelf in Claude is de bron van waarheid; houd de kopie bij als de taak verandert.

## Beveiliging

- De publishable key in `config.js` is bedoeld voor de browser.
- Alle tabellen hebben row level security. Alleen ingelogde gebruikers mogen lezen, schrijven kan niet via de browser.
- Nieuwe aanmeldingen staan uit in Supabase Auth (controleer dit na wijzigingen aan Auth-instellingen).
- Functies (sinds 7-12-2026, `supabase/rechten.sql`): `public` en `anon` mogen geen enkele functie uitvoeren; `authenticated` alleen de lezende. Functies die schrijven of pagina's ophalen zijn alleen voor de runs en pg_cron (die als eigenaar draaien). Nieuwe functies krijgen standaard geen uitvoerrecht voor `public` en `anon`; zet een nieuwe functie die alleen voor de runs is in de lijst in `rechten.sql` en draai dat bestand opnieuw.

## Werkwijze

- Wijzigingen worden door Claude gepusht naar de branch `claude/updates`, nooit direct naar `main`.
- Na review merge je naar `main`. Een statische host (GitHub Pages, Cloudflare Pages of Netlify) publiceert `main`.
- Databasewijzigingen gaan via een Supabase-migratie. Leg ze daarna vast in `supabase/`.

## Herhalingen, rente en buitenlandse bronnen (sinds 19-11-2026)

- **Geen herhaald nieuws.** Dag- en feedrun krijgen via `eerder_nieuws(datum, 8)` het nieuws van de afgelopen 8 dagen (en de feedberichten van vandaag). Een bericht over een gebeurtenis die daar al in staat komt niet opnieuw, ook niet via een andere bron of als latere bespreking, tenzij er een nieuw feit is. Elk bericht van de dagrun krijgt een `gebeurd`-datum (datum van de gebeurtenis zelf); ligt die vóór de periode, dan haalt `bouw.py` het weg. `bouw.py` markeert kandidaten die op eerder nieuws lijken (tekstvergelijking). Links worden vergeleken na `norm_url` (www, hoofdletters, dubbele slash, utm-parameters), in de database én in het script; `import_edition` slaat links over die de afgelopen 21 dagen al in een dagedite stonden. Het weekoverzicht sluit berichten uit het vorige weekoverzicht uit (`week_kandidaten` geeft `vorige_week` mee).
- **Rentewijzigingen zijn geen belangrijk nieuws.** Tariefwijzigingen van geldverstrekkers en rente-overzichten komen niet in de top (dag en week) en niet als los bericht; ze staan in het renteblok (`rente_wijzigingen`) en in `vooruitzicht`. ECB-rentebesluiten blijven gewoon nieuws.
- **Nederlandse bronnen gaan voor.** Europese instellingen (ECB, EBA, Europese Commissie, ESMA, AMLA, BIS) zijn toegestaan. Een andere buitenlandse bron mag alleen als het over een Nederlandse partij, de Nederlandse markt of een gevolgd bedrijf gaat, of bij aantoonbaar grote Europese of wereldwijde impact; de dagrun moet daar een reden bij geven (`buitenland`), anders haalt `bouw.py` het weg. In de top alleen bij grote impact.
- **Controle.** `top_signalen(datum, 'dag'|'week')` meldt herhaling, rente of buitenlandse bron in de top; de controle-run van 09:30 begint dan met "LET OP: top".

## Bronnen, inhalen en blokkades (sinds 23-11-2026)

- **Feeds in plaats van homepages.** InFinance (`infinance.nl/feed/`), Hypotheek Businessclub (`hypotheekbusinessclub.nl/feed/`) en Findinet (`findinet.nl/feed/`) worden als RSS gelezen; de homepages gaven maar een deel van de berichten met datum. Nieuw: AFM (`afm.nl/nl-nl/rss`) en NOS Economie (met zoekwoordenfilter). Consultancy.nl staat uit. AMweb blijft een pagina (geen werkende feed).
- **Ritme.** `bronnen.ritme` is `dag` of `week`. Kifid staat op `week`: de feedrun leest het alleen op maandag (of als het langer dan 7 dagen geleden is).
- **Inhalen.** De feedrun begint per bron bij het vroegste van "07:00 de ochtend ervoor" en `laatste_ok` (maximaal 7 dagen terug). Mislukt een run, dan haalt de volgende het gemiste nieuws in. WordPress-feeds die te kort zijn, worden aangevuld met `?paged=2`.
- **Snel stoppen.** Is WebFetch in de run niet beschikbaar, dan stopt de feedrun meteen met FOUT (geen subagents of omwegen) en blijft `laatste_ok` staan.
- **Controle.** De controle van 09:30 meldt "ALARM: feedrun" als geen enkele dagbron vandaag gelukt is, en "LET OP: feedrun deels" als een deel mislukte.
- **Geblokkeerde domeinen.** Tabel `geblokkeerde_domeinen`. Feed- en dagrun lezen `geblokkeerd()` (gemeld in de afgelopen 14 dagen) en openen daar geen artikelpagina's; nieuwe blokkades melden ze via `meld_blokkade(jsonb)`. Een domein dat 14 dagen niet is gemeld, valt vanzelf van de lijst en wordt dan weer geprobeerd. De lijst geldt niet voor de feeds zelf.

## Feeds in de database en tarieven (sinds 23-11-2026, middag)

- **Feeds zonder AI.** `feeds_ophalen()` (pg_cron, elk uur op minuut 50 UTC) haalt alle actieve rss-bronnen op met de `http`-extensie, leest de items met xpath en zet nieuwe items in `feed_ruw` (unieke link per bron, items ouder dan 30 dagen worden overgeslagen). Bij bronnen met `filter_modus = 'zoekwoorden'` worden items zonder trefwoord (`feed_trefwoord`) meteen als verwerkt gemarkeerd, net als items waarvan de link al in een editie staat. `bronnen.laatste_ok`/`laatste_fout` van rss-bronnen worden door deze functie bijgehouden.
- **Feedrun.** Leest `feed_nieuw(van, tot)` (onverwerkte items, 7 dagen terug), beoordeelt en schrijft via `voeg_items_toe`, en meldt alle beoordeelde items af met `feed_verwerkt(jsonb)`, dat ook een regel in `feed_runs` schrijft. Een gemiste dag wordt dus vanzelf ingehaald. Alleen pagina-bronnen (AMweb, wekelijks Kifid) leest de run nog zelf.
- **Tarieven.** Opdracht D van de dagrun geeft de volledige Moneywise-tabellen (5, 10, 20 jaar NHG en 10 jaar 100% LTV) en de tariefkaarten van Argenta en Vista door aan `tarieven_opslaan(jsonb)`. De database bepaalt dan zelf `rente_wijzigingen` (laagste reguliere tarief per verstrekker, vergeleken met de vorige stand met een oudere peildatum; groene producten tellen niet mee) en de watchlist (`watch_tarieven`). Tabel `tarieven`.
- **Dagrun.** Zes subagents: M1 markt en keten, M2 AI, M3 cijfers/strategie/personalia, C bedrijvenmonitor (haiku), T toezicht en compliance, D kerncijfers/tarieven/vooruitzicht (sonnet). Op vrijdag schrijft de hoofdrun de duiding uit het nieuws van de week.
- **LinkedIn-radar** draait op maandag en donderdag; de run kijkt 14 dagen terug.

## Nieuwsbrief (weekmail)

`select public.week_mail('JJJJ-MM-DD')` (vrijdagdatum) geeft `{onderwerp, html, tekst, items, mail_verzonden_at}`. De HTML is e-mailveilig en volgt de weekpagina: links het nieuws, rechts het rentepaneel (week in één regel, kerncijfers, positie, top 5, rentecurve) en onderaan "Wie beweegt eerst" (NHG 10 jaar, 14 dagen). Alle opmaak staat inline: de generator schrijft korte klassen en `mail_inline()` zet die om volgens `mail_stijl()`; een `<style>`-blok en klassen gingen bij verzenden verloren (testmail 11-12). De drie kolommen zijn een gewone tabel; op een telefoon moet je inzoomen of opzij schuiven. "Meer context" staat op verzoek niet in de mail (`mail_ctx()` bestaat nog). Grootte ca. 70 KB. De geplande taak `runs/weekmail.md` verstuurt hem via Gmail en zet `editions.mail_verzonden_at`, zodat er nooit twee keer wordt gemaild. De functie is niet aanroepbaar voor `anon`/`authenticated`.

## LinkedIn-radar

Volgt openbare LinkedIn-activiteit van de belangrijkste bedrijven (Achmea, Argenta, Vista, Stater, Quion, Ohpen, HDN, Yellowtail/Davinci/Conclusion, Blinqx, ROMEO, Oper) en hun bestuurders.

- **Volglijst**: tabel `linkedin_accounts` (bedrijfspagina's en personen, met functie, bron en peildatum van die functie, prioriteit 1–3, LinkedIn-vanity `slug`). Aanpassen kan met SQL in Supabase of door het in een chat te vragen. Zet `actief=false` in plaats van te verwijderen.
- **Hoe posts binnenkomen**: LinkedIn blokkeert geautomatiseerd ophalen en verbiedt scrapen, dus de run leest LinkedIn niet zelf. Hij zoekt via zoekmachines naar openbare posts en via de media naar uitspraken van gevolgde bestuurders. Een post wordt alleen opgeslagen als de datum vaststaat:
  1. uit de postlink zelf: het activity-ID bevat het plaatsingstijdstip (`ID >> 22` = milliseconden sinds 1970), zie `linkedin_ts()`;
  2. uit een expliciete `datePublished` in het zoekresultaat;
  3. uit de publicatiedatum van een media-artikel (`gevonden_via = 'media'`).
  Relatieve leeftijden ("3w") worden nooit gebruikt. Dekking is daardoor niet volledig: posts verschijnen soms pas dagen later, en niet elke post is vindbaar.
- **Opslag**: `linkedin_posts` (kern in eigen woorden, waarom, thema, labels, relevantie 1–3; geen volledige posttekst), `linkedin_runs` (log per run). De run schrijft alleen via `linkedin_voeg_toe(jsonb)`, die links normaliseert, datums afleidt en controleert, ontdubbelt en de run logt. Signalen (mogelijke functiewissels) komen in `linkedin_accounts.opmerking`; de run wijzigt functies niet zelf.
- **Website**: tab LinkedIn (filters, activiteit per bedrijf, volglijst met signalen), blok "Nieuw op LinkedIn" in de dagweergave (posts die die ochtend zijn gevonden) en "LinkedIn deze week" in de weekweergave.
- **Weekmail en weekweergave**: blok "LinkedIn deze week" via `linkedin_week(datum)`: posts geplaatst zaterdag t/m vrijdag, plus eerder geplaatste posts die pas na de vorige weekmail zijn gevonden (gemarkeerd "eerder geplaatst, deze week gevonden"). Zo komt elke post precies één keer in een weekmail. Relevantie ≥ 2, maximaal 10. Zonder posts verschijnt het blok niet en is de mail identiek aan voorheen.
- **Terugkijkperiode**: de run zoekt posts van de afgelopen 14 dagen.

## Voorkant (sinds 6-12-2026)

Vijftien verbeteringen vanuit vijf perspectieven (directeur hypotheekbank, fintech, ontwikkelaar, hoofdredacteur, adviseur). De database-kant staat in `supabase/voorkant.sql`.

- **Namen.** `weergavenaam()` maakt van elke schrijfwijze één naam (Attens Hypotheken → Attens, MUNT → Munt). Triggers op `kerncijfers` en `editions` passen dat bij elke opslag toe; de kleuren komen uit de tabel `eigen_labels` (eigen = groen, volgen = blauw) in plaats van een lijst in `app.js`.
- **Positie en rentematrix.** View `tarief_dag` (laagste reguliere tarief per aanbieder per dag). `onze_positie(datum)` geeft per eigen en gevolgd label de plek op Moneywise per scenario, op de laatste meting van de dag (via `peloton`), met de plek en het tarief van dezelfde dag vorige week (`oud_rang`, `oud`, `stap`); `tot1` is het aantal bp boven #1. Zonder metingen valt hij terug op `onze_positie_dag` (ochtendstand). Site en weekmail tonen: plek, ▲▼ plekken t.o.v. vorige week, en "N bp" achter #1; `rente_matrix(datum, 'dag'|'week')` geeft per verstrekker de stap in bp. Zonder tarieven (vóór 23-11) toont de site de tekstlijst van de run.
- **Marge.** Geen vaste norm van 125 bp meer, maar de bandbreedte van de laatste 30 noteringen, plus één duidende regel (swap, rente, marge over een week).
- **Lezen en delen.** Filter op Hypo, Digi en Board (onthouden per browser; andere berichten klappen in tot één regel). Elk bericht heeft een eigen link (`#dag/2026-12-03/i123`) en een knop Deel die kop, zin, bron en link kopieert.
- **Koppen en datum.** Elk bericht toont een kop en, waar die afwijkt van de editie, de nieuwsdatum. De runs geven sinds 6-12 elk bericht een kop (AANVULLING KOPPEN onderaan feedrun, dagrun en weekoverzicht); de berichten sinds 23-11 hebben er achteraf een gekregen.
- **Bezoek.** De site onthoudt per browser de laatst geziene dageditie. Gemiste edities worden gemeld en het blok Eerder (`eerdere_top`) klapt dan open.
- **Verantwoording.** Eén regel met beoordeelde feedberichten, bronnen en opgenomen berichten (`verantwoording(datum)`). De productienotities van de run (`niet_gevonden`, `basis`) staan ingeklapt onder Bronnen en beperkingen.
- **Indeling (sinds 7-12-2026).** Op desktop staan de tabbladen in een donkere kolom links (blijft staan bij scrollen) en het rentepaneel rechts van het nieuws. Het actieve tabblad is wit en loopt door in de pagina (map-tab, met afgeronde binnenhoeken); boven de pagina staat de naam van het tabblad als kop (`#ptitel`, gezet door de router). Onder 1100 px breed staat het rentepaneel boven het nieuws, met de kerncijfers ingeklapt tot één regel. Bovenin het rentepaneel staat een samenvatting van de rentewijzigingen die naar het tabblad Rentes linkt.
- **Wat komt eraan** (tabblad Dossiers, sinds 8-12-2026 een agenda in plaats van een tijdas). Per maand een kolom; per moment een datumblokje (dag, weekdag, maand; gestippeld met "ca." als de datum onzeker is), de titel, de soort met een gekleurde ruit, het dossier en "over N dagen". De komende drie maanden staan open, de rest onder het inklapbare "Verder weg". Klik gaat naar het dossier.
- **Telefoon.** Vaste kopregel met datum en zoekknop, tabs die horizontaal scrollen, kerncijfers als één regel die uitklapt.
- **Inklapbaar.** Alles wat open en dicht kan heeft hetzelfde teken: een rond knopje met een pijl die naar beneden draait als het open is (`details > summary::before` in `style.css`). Berichten die het labelfilter inklapt krijgen hetzelfde knopje. Nieuwe inklapbare stukken maak je met `<details>`/`<summary>`, dan krijgen ze het teken vanzelf.
- **Zoeken.** Zoekveld in de kopbalk, overal beschikbaar. `zoek_items(q)` zoekt met de Nederlandse volledige-tekstindex in kop, zin, categorie, waarom en impact, toont elk bericht één keer en de site markeert de treffers.
- **Binnenkort.** Strook met komende data uit de agenda van de weekedities en de tabel `kalender` (`binnenkort(datum)`).
- **Rentes** (tabblad, sinds 7-12-2026; was Grafieken, oude links `#grafieken` gaan naar `#rentes`). Van boven naar beneden: Peloton, Wie beweegt eerst, kerncijfers en tarief per aanbieder. Het blok Rentewijzigingen (matrix plus vooruitzicht) is op 8-12-2026 op verzoek weggehaald; de samenvatting in één regel bovenin het rentepaneel van Dag en Week blijft. Eén scenariokeuze bovenin geldt voor Peloton, Wie beweegt eerst en Tarief per aanbieder. Datum kiezen kan: vandaag plus de datums van de dagoverzichten (`#rentes/<datum>`).
- **Grafieken** (op Rentes). Rente, swap, marge en top 5 NHG elk op een eigen as. Dagen met een verouderde bronpagina staan in `kerncijfers.verouderd` en worden overgeslagen (12-11 en 18-11; 23-11 is herrekend uit de tarieven). Nieuw: tarief per aanbieder over tijd, met eigen labels standaard aan.
- **Beveiliging.** supabase-js staat vast op 2.120.0 in `vendor/` (zie `vendor/README.md`); een Content-Security-Policy in `index.html` staat alleen scripts van de eigen site en verbindingen met het eigen Supabase-project toe. Pas de URL in de CSP aan als `config.js` verandert.
- **Visuele test.** `python3 test/voorkant.py` draait de echte site tegen een nagebootste Supabase met verzonnen data (`test/data.json`, gemaakt door `test/maak_data.py`), maakt schermafdrukken op desktop en telefoon in `test/uit/` en faalt bij fouten in de console. Gebruik nooit een echte datadump in de repo: de repo is openbaar.

## Lange samenvattingen (sinds 8-12-2026)

Naast de korte zin heeft elk artikel een lange samenvatting van ongeveer 200 woorden, zodat de context bewaard blijft, ook nadat de opgehaalde artikeltekst na 30 dagen uit `pagina_cache` verdwijnt. Database: `supabase/samenvattingen.sql`.

- **Per artikel, niet per bericht.** Tabel `artikel_samenvatting`, sleutel `norm_url(bron_url)`. Een artikel in dag-, week- en toplijst deelt één samenvatting. Velden: `tekst` (2 tot 4 alinea's), `feiten`, `partijen` (naam en standpunt), `vervolg` (datum en stap), `basis` (`artikel` = hele artikel, `intro` = alleen titel en intro, bij betaalmuur of blokkade), `door` en tijdstempels.
- **Schrijven.** Alleen de runs: dagrun en feedrun halen met `samenvatting_werk(datum, max)` de artikelen zonder samenvatting op (met de artikeltekst uit `pagina_cache`) en slaan op met `samenvattingen_opslaan(jsonb)`. De functie controleert lengte (artikel 50-320 woorden, intro 25-200), lijstgroottes, datums en of de link bij een bericht hoort; een geweigerde samenvatting raakt het bericht niet. De feedrun pakt daarbij ook achterstand op (bijvoorbeeld artikelen die het weekoverzicht toevoegde).
- **Op de site.** Onder elk bericht met een samenvatting een inklapbaar stuk **Meer context**: alinea's, feiten en cijfers, wie zegt wat, wat volgt, en waarop de samenvatting is gebaseerd. De site haalt alle samenvattingen van een scherm in één aanroep op (`samenvattingen(urls)`).
- **Zoeken** doorzoekt ook de samenvattingen (treffers in kop en zin wegen zwaarder). Staat de treffer alleen in de samenvatting, dan klapt Meer context op het zoekscherm open, met de treffer gemarkeerd.
- De samenvattingen zelf staan alleen in de database, niet in deze repo.

## Peloton en golvenkaart (sinds 7-12-2026)

Twee weergaven op basis van de tarieven per aanbieder op Moneywise (laagste reguliere tarief, zonder groene producten). Database: `supabase/peloton.sql`.

- **Peloton** (bovenaan het tabblad Rentes): alle aanbieders van één scenario als stippen op een tariefas, de kopgroep (top 5) gearceerd, eigen labels groen en gevolgde blauw. Bij het openen schuiven de stippen van de stand van een week eerder (of de vorige dag, of 30 dagen eerder) naar nu; ▶ Afspelen herhaalt dat. Onder de as per eigen en gevolgd label: plek, afstand tot plek 5 en tot #1, verschuiving in plekken. Functie: `peloton(datum, pagina, terug)`.
- **Wie beweegt eerst** (op Rentes, 14/30/60 dagen): een rij per aanbieder, een kolom per meetdag, elke cel de tariefstap in bp (groen omlaag, rood omhoog), de swapstap erboven. Rijen op volgorde van de eerste stap: voorlopers boven. Gestippeld = de stap viel in een venster van meer dan 30 uur (weekeinde); * = ander laagste product; nieuw/weg = in of uit de lijst. Klik of tik op een cel voor het exacte venster. Functie: `tarief_golven(tot, dagen, pagina)`.

**Aanvoer zonder AI.** `tarieven_ophalen()` (pg_cron, elke dag 3 keer) leest de pagina's met `pagina_lezen` en `moneywise_lezen`. Een pagina telt alleen als de standdatum gelezen is, het aantal regels gelijk is aan wat Moneywise zelf noemt (minstens 15), alle tarieven tussen 1 en 9% liggen en de stand niet ouder is dan al bekend. Elke meting staat in `tarief_ophaal` (met fout); `tarief_reeks` bewaart per aanbieder alleen de veranderingen, met het venster waarin die vielen (`vorige` → `vanaf`). De ochtendmeting op werkdagen gaat ook als dagstand naar `tarieven` (via `tarieven_opslaan`), zodat kerncijfers, positie en rentematrix niet meer van de dagrun afhangen; de dagrun mag dezelfde dag opnieuw opslaan. `swap_reeks` krijgt de 10 laatste slotkoersen van BlueGamma bij elke meting (weekeinddatums worden overgeslagen) en is aangevuld uit de kerncijfers.

**Bekende beperkingen.** Moneywise toont ongeveer 23 aanbieders, niet de hele markt. Het tijdstip is wanneer Moneywise de wijziging toonde, niet de ingangsdatum bij de aanbieder. De standdatum van Moneywise is geen betrouwbaar tijdstip (op 27-11 veranderden tarieven bij een ongewijzigde datum). Tot 7-12-2026 is de reeks opgebouwd uit één dagstand per werkdag (07:30); maandag bevat dan ook het weekeinde.

**Hersteld.** `tarief_wijzigingen()` en `rente_matrix()` vergeleken alleen met een stand met een oudere standdatum; daardoor ontbraken op 27-11 de verlagingen van ING, Tulp, Vista en Florius in het renteblok. Ze vergelijken nu met de vorige opgeslagen dag.

**Controle.** `run_signalen()` (nu in `peloton.sql`) meldt ook een ontbrekende of mislukte meting door de database en een swap ouder dan 4 dagen.

## Dossiers (sinds 7-12-2026)

Tabblad **Dossiers**: verhaallijnen die over weken doorlopen (bijvoorbeeld normen 2027, aflossingsvrij, DORA, de ECB-wissel). Database: `supabase/dossiers.sql`. De inhoud zelf (dossiers, zoekregels, teksten, momenten) staat alleen in de database.

- **Overzicht** (`#dossiers`): strook "Wat komt eraan" met alle komende momenten op één tijdas, en een kaart per dossier met activiteit per week (12 weken), laatste berichten en het volgende moment. Keuzelijst om direct een dossier te openen, filter op Hypo/Digi/Board en ☆ volgen (per browser, met "alleen gevolgd").
- **Volgorde** (`dossiers_lijst()`): score = aantal berichten + 3 per bericht van de afgelopen 7 dagen (nieuwsdatum), daarna het laatste bericht. Grote dossiers staan vooraan; een dossier met nieuws deze week schuift naar voren. De kaarten zijn genummerd en tonen "N deze week"; de keuzelijst en de knoppen vorige/volgende op de dossierpagina volgen dezelfde volgorde.
- **PDF mailen**: op het overzicht en op een dossierpagina. De knop maakt in de browser een PDF (jsPDF, zelf gehost in `vendor/`, alleen geladen als iemand de knop gebruikt) van wat je ziet: het overzicht volgt de filters, de dossierpagina geeft stand van zaken, betekenis, open vragen, wat komt eraan, spelers en de verhaallijn. Waar de browser delen met bijlage kan (telefoon, Chrome/Edge op Windows) opent het deelmenu met de PDF als bijlage; anders wordt de PDF gedownload en opent de mailapp met onderwerp en tekst, en voeg je de PDF zelf toe (een mailto-link kan geen bijlage meegeven). "alleen PDF" downloadt zonder mail.
- **Volgen** (ster) wordt per browser bewaard in `localStorage` (`hm.dosVolg`), niet in de database.
- **Dossierpagina** (`#dossiers/<slug>`): kern, stand van zaken, kerncijfers, een tijdlijn met een baan per rol (besluit, standpunt, cijfers, aankondiging, ontwikkeling) plus momenten, de verhaallijn per maand met "In aantocht", en opzij de duiding ("wat betekent het voor ons"), open vragen, wat komt, spelers (klik = filter), LinkedIn-stemmen en verwante dossiers. Berichten van na je vorige bezoek en van na de laatste stand zijn gemarkeerd.
- **Dag- en weekweergave**: elk bericht dat bij een dossier hoort, krijgt een label met een link naar het dossier (★ bij een gevolgd dossier).
- **Koppelen zonder AI**: elk dossier heeft een zoekregel (regex op kop, zin en categorie); de trigger `items_dossiers` koppelt nieuwe en gewijzigde berichten direct. Handmatige correcties: `dossier_items.uitgesloten` of `bron = 'hand'`. Regel aangepast? `select public.dossier_regel_toepassen('<slug>');`
- **Bijwerken**: het weekoverzicht (vrijdag) leest `dossier_werk()` en werkt per dossier met nieuwe berichten stand, duiding, open vragen, momenten en rollen bij via `dossier_bijwerken(jsonb)` (zie AANVULLING DOSSIERS in `runs/weekoverzicht.md`). Die functies zijn alleen voor de runs.
