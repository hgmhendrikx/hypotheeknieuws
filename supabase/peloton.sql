-- Peloton en golvenkaart (sinds 7-12-2026)
--
-- Twee nieuwe weergaven op de site hebben per scenario (NHG 5/10/20 jaar, 100% LTV 10 jaar) het laagste
-- reguliere tarief van elke aanbieder op Moneywise nodig, met het moment waarop een wijziging voor het eerst
-- te zien was, en de 10-jaars swap per handelsdag.
--
-- Waarom een eigen aanvoer:
--   * De tarieven kwamen alleen via de dagrun (opdracht D, een AI-subagent). Valt die uit, dan ontbreekt de dag.
--     De database leest dezelfde pagina's sinds 2-12 al foutloos (kerncijfers_berekenen, telling klopt elke dag);
--     tarieven_ophalen() gebruikt die lezer nu ook voor de tarieven zelf.
--   * Eén meting per werkdag om ±07:30 legt een wijziging op de verkeerde dag: maandag krijgt alles van vrijdag
--     tot en met zondag. Daarom drie metingen per dag, ook in het weekeinde. Elke meting komt in tarief_ophaal;
--     tarief_reeks bewaart per aanbieder alleen de veranderingen, met het venster waarin die viel
--     (vorige = laatste meting met het oude tarief, vanaf = eerste meting met het nieuwe).
--   * De standdatum van Moneywise ("bijgewerkt op") is geen betrouwbare tijdsaanduiding: op 27-11 veranderden
--     tarieven van ING, Tulp, Vista en Florius terwijl de pagina nog "26 november" zei. Daardoor misten
--     tarief_wijzigingen() en rente_matrix() die stappen (renteblok 27-11 leeg). Beide vergelijken nu met de
--     vorige opgeslagen dag, ongeacht de standdatum; een verouderde pagina wordt al bij het opslaan geweigerd.
--
-- Beperkingen (ook op de site vermeld):
--   * Moneywise toont ongeveer 23 aanbieders, niet de hele markt.
--   * Het moment is het moment waarop Moneywise de wijziging toonde, niet de ingangsdatum bij de aanbieder.
--   * Tot 7-12-2026 is de reeks opgebouwd uit de dagelijkse stand van de dagrun (één meting per werkdag).

set local hm.onderhoud = 'aan';

-- ---------- 1. Tabellen
create table if not exists public.tarief_ophaal (
  id bigint generated always as identity primary key,
  opgehaald_at timestamptz not null default now(),
  pagina text not null check (pagina in ('nhg_5','nhg_10','nhg_20','ltv100_10')),
  stand date,                 -- "bijgewerkt op" van Moneywise
  verwacht int,               -- aantal regels dat Moneywise noemt
  gevonden int,               -- aantal regels dat gelezen is
  aanbieders int,             -- aantal aanbieders met een regulier tarief
  wijzigingen int,            -- aantal veranderingen in tarief_reeks door deze meting
  dagstand boolean not null default false,  -- ook als dagstand in tarieven opgeslagen
  bron text not null default 'database' check (bron in ('database','dagrun')),
  fout text                   -- null = gelukt
);
create index if not exists tarief_ophaal_idx on public.tarief_ophaal (pagina, opgehaald_at desc);

create table if not exists public.tarief_reeks (
  id bigint generated always as identity primary key,
  pagina text not null check (pagina in ('nhg_5','nhg_10','nhg_20','ltv100_10')),
  naam text not null,         -- weergavenaam
  tarief numeric(5,2),        -- null bij soort 'weg'
  product text,
  soort text not null check (soort in ('start','wijziging','nieuw','weg','terug')),
  vanaf timestamptz not null, -- eerste meting met deze stand
  vorige timestamptz,         -- laatste meting met de vorige stand: de wijziging viel tussen vorige en vanaf
  tot timestamptz not null,   -- laatste meting met deze stand
  stand date,
  bron text not null default 'database' check (bron in ('database','dagrun'))
);
create unique index if not exists tarief_reeks_uniek on public.tarief_reeks (pagina, naam, vanaf);
create index if not exists tarief_reeks_vanaf on public.tarief_reeks (pagina, vanaf);

create table if not exists public.swap_reeks (
  datum date primary key,     -- handelsdag
  swap10 numeric(6,3) not null,
  bron text not null default 'bluegamma',
  opgehaald_at timestamptz not null default now()
);

alter table public.tarief_ophaal enable row level security;
alter table public.tarief_reeks enable row level security;
alter table public.swap_reeks enable row level security;
drop policy if exists "ingelogd leest tarief_ophaal" on public.tarief_ophaal;
drop policy if exists "ingelogd leest tarief_reeks" on public.tarief_reeks;
drop policy if exists "ingelogd leest swap_reeks" on public.swap_reeks;
create policy "ingelogd leest tarief_ophaal" on public.tarief_ophaal for select to authenticated using (true);
create policy "ingelogd leest tarief_reeks" on public.tarief_reeks for select to authenticated using (true);
create policy "ingelogd leest swap_reeks" on public.swap_reeks for select to authenticated using (true);
revoke insert, update, delete, truncate on public.tarief_ophaal, public.tarief_reeks, public.swap_reeks from anon, authenticated;

-- ---------- 2. Laagste reguliere tarief per aanbieder uit Moneywise-regels [[aanbieder, product, tarief], ...]
-- Zelfde regels als tarief_dag en opdracht D: geen groene/energielabel/duurzame producten; hetzelfde product twee
-- keer: het hogere tarief; daarna het laagste per weergavenaam.
create or replace function public.tarief_laagste_regels(p_regels jsonb)
 returns table (naam text, tarief numeric, product text)
 language sql immutable set search_path to 'public'
as $f$
  with r as (select e->>0 a, coalesce(e->>1, '') p, replace(e->>2, ',', '.')::numeric t from jsonb_array_elements(p_regels) e),
  dp as (select a, p, max(t) t from r group by 1, 2),
  reg as (select public.weergavenaam(a) naam, p, t from dp where p !~* '(groen|energielabel|duurza)')
  select distinct on (reg.naam) reg.naam, reg.t, reg.p from reg order by reg.naam, reg.t, reg.p
$f$;

-- ---------- 3. Eén meting verwerken in tarief_reeks. p_rijen = [[naam, tarief, product], ...]
-- Geeft het aantal veranderingen terug (nieuw, gewijzigd, weg, terug).
create or replace function public.tarief_reeks_verwerk(p_pagina text, p_rijen jsonb, p_moment timestamptz, p_stand date, p_bron text)
 returns int language plpgsql set search_path to 'public'
as $f$
declare r record; l public.tarief_reeks; n int := 0; leeg boolean;
begin
  select not exists (select 1 from tarief_reeks where pagina = p_pagina) into leeg;
  for r in select e->>0 as naam, (e->>1)::numeric as tarief, e->>2 as product from jsonb_array_elements(coalesce(p_rijen, '[]')) e loop
    l := null;
    select * into l from tarief_reeks where pagina = p_pagina and naam = r.naam order by vanaf desc limit 1;
    if l.id is not null and l.vanaf >= p_moment then continue; end if;  -- al verwerkt
    if l.id is not null and l.tarief is not distinct from r.tarief then
      update tarief_reeks set tot = greatest(tot, p_moment) where id = l.id;
    else
      insert into tarief_reeks (pagina, naam, tarief, product, soort, vanaf, vorige, tot, stand, bron)
      values (p_pagina, r.naam, r.tarief, r.product,
              case when leeg then 'start' when l.id is null then 'nieuw' when l.tarief is null then 'terug' else 'wijziging' end,
              p_moment, l.tot, p_moment, p_stand, p_bron);
      if not leeg then n := n + 1; end if;
    end if;
  end loop;
  -- Aanbieders die deze keer ontbreken: één regel 'weg'
  for l in select distinct on (t.naam) t.* from tarief_reeks t where t.pagina = p_pagina order by t.naam, t.vanaf desc loop
    if l.tarief is not null and l.tot < p_moment
       and not exists (select 1 from jsonb_array_elements(coalesce(p_rijen, '[]')) e where e->>0 = l.naam) then
      insert into tarief_reeks (pagina, naam, tarief, product, soort, vanaf, vorige, tot, stand, bron)
      values (p_pagina, l.naam, null, null, 'weg', p_moment, l.tot, p_moment, p_stand, p_bron);
      n := n + 1;
    end if;
  end loop;
  return n;
end $f$;

-- ---------- 4. Swap per handelsdag uit BlueGamma (de pagina toont de laatste 10 slotkoersen)
-- Weekeinddatums worden overgeslagen (BlueGamma toonde op 4-12 een slot op zondag 29-11).
create or replace function public.swap_bijwerken()
 returns int language plpgsql set search_path to 'public'
as $f$
declare n int := 0; m text[]; d date;
begin
  for m in select regexp_matches(c.tekst, '\n(\d{1,2} [A-Z][a-z]{2} \d{4}) \| ([0-9.]+)%', 'g') from pagina_cache c
            where c.url_norm = public.norm_url('https://www.bluegamma.io/euribor-swap-rates/10-year-euribor-swap-rate') and c.uitkomst = 'ok' loop
    d := to_date(m[1], 'DD Mon YYYY');
    if extract(isodow from d) <= 5 and m[2]::numeric between 0 and 10 and d <= current_date then
      insert into swap_reeks (datum, swap10) values (d, m[2]::numeric)
      on conflict (datum) do update set swap10 = excluded.swap10, opgehaald_at = now()
        where swap_reeks.swap10 is distinct from excluded.swap10;
      n := n + 1;
    end if;
  end loop;
  return n;
end $f$;

-- ---------- 5. Ophalen: drie keer per dag (pg_cron), zonder AI
-- Leest de vier Moneywise-pagina's en BlueGamma, controleert elke pagina (standdatum, aantal regels gelijk aan
-- wat Moneywise noemt, minstens 15 regels, tarieven tussen 1 en 9%, niet ouder dan al bekend) en verwerkt
-- alleen goedgekeurde pagina's. De ochtendmeting op werkdagen wordt ook als dagstand in tarieven opgeslagen
-- (tarieven_opslaan), zodat kerncijfers, rentematrix en positie niet meer van de dagrun afhangen. De dagrun mag
-- daarna dezelfde dag opnieuw opslaan; dat geeft dezelfde of een nieuwere stand.
create or replace function public.tarieven_ophalen(p_dagstand boolean default null)
 returns jsonb language plpgsql set search_path to 'public'
as $f$
declare
  mw constant text := 'https://www.moneywise.nl/hypotheek/rente/annuiteit/';
  urls text[] := array[mw || '5-jaar-rentevast/nhg/', mw || '10-jaar-rentevast/nhg/', mw || '20-jaar-rentevast/nhg/', mw || '10-jaar-rentevast/100/'];
  pags text[] := array['nhg_5', 'nhg_10', 'nhg_20', 'ltv100_10'];
  u_bg constant text := 'https://www.bluegamma.io/euribor-swap-rates/10-year-euribor-swap-rate';
  lok timestamp := now() at time zone 'Europe/Amsterdam';
  dagstand boolean := coalesce(p_dagstand, extract(isodow from lok) <= 5 and extract(hour from lok) < 9);
  i int; c public.pagina_cache; p jsonb; rijen jsonb; fout text; n int; maxstand date;
  uit jsonb := '[]'; snap jsonb := '[]'; nsw int;
begin
  perform public.paginas_lezen(urls || u_bg, 0, 0.5);
  for i in 1..4 loop
    c := null; p := null; rijen := null; n := null; fout := null;
    select * into c from pagina_cache where url_norm = public.norm_url(urls[i]);
    if c.url_norm is null or c.uitkomst is distinct from 'ok' then
      fout := 'pagina niet gelezen: ' || coalesce(c.uitkomst, 'geen antwoord');
    else
      p := public.moneywise_lezen(c.tekst);
      fout := p->>'fout';
      if fout is null and (p->>'gevonden')::int < 15 then fout := 'te weinig regels'; end if;
      if fout is null and exists (select 1 from jsonb_array_elements(p->'regels') e where (e->>2)::numeric not between 1 and 9) then
        fout := 'tarief buiten 1-9%';
      end if;
      if fout is null then
        select max(o.stand) into maxstand from tarief_ophaal o where o.pagina = pags[i] and o.fout is null;
        if (p->>'stand')::date < maxstand then
          fout := format('verouderde pagina (stand %s, al bekend %s)', p->>'stand', maxstand);
        end if;
      end if;
    end if;
    if fout is null then
      select jsonb_agg(jsonb_build_array(x.naam, x.tarief, x.product)) into rijen from public.tarief_laagste_regels(p->'regels') x;
      n := public.tarief_reeks_verwerk(pags[i], rijen, c.opgehaald_at, (p->>'stand')::date, 'database');
      if dagstand then
        snap := snap || jsonb_build_object('bron', 'moneywise', 'pagina', pags[i], 'peil', p->>'stand', 'regels', p->'regels');
      end if;
    end if;
    insert into tarief_ophaal (opgehaald_at, pagina, stand, verwacht, gevonden, aanbieders, wijzigingen, dagstand, fout)
    values (coalesce(c.opgehaald_at, now()), pags[i], (p->>'stand')::date, (p->>'verwacht')::int, (p->>'gevonden')::int,
            jsonb_array_length(rijen), n, dagstand and fout is null, fout);
    uit := uit || jsonb_build_object('pagina', pags[i], 'stand', p->>'stand', 'aanbieders', jsonb_array_length(rijen),
                                     'wijzigingen', n, 'fout', fout);
  end loop;
  if jsonb_array_length(snap) > 0 then
    perform public.tarieven_opslaan(jsonb_build_object('datum', lok::date, 'paginas', snap));
  end if;
  nsw := public.swap_bijwerken();
  return jsonb_build_object('moment', now(), 'dagstand', dagstand, 'paginas', uit, 'swap_regels', nsw);
end $f$;

revoke execute on function public.tarief_reeks_verwerk(text, jsonb, timestamptz, date, text) from public, anon, authenticated;
revoke execute on function public.swap_bijwerken() from public, anon, authenticated;
revoke execute on function public.tarieven_ophalen(boolean) from public, anon, authenticated;

-- ---------- 6. Peloton: alle aanbieders van één scenario op een moment, met de stand van p_terug dagen eerder
-- p_datum = de editie; het moment is het einde van die dag (vandaag: nu). Vorm:
-- {pagina, moment, vergelijk, stand, aanbieders, laatste:{at, fout}, rijen:[{naam, label, tarief, product, rang, van,
--  tot1, tot5, oud, oud_rang, sinds, nieuw}]}
create or replace function public.peloton(p_datum date, p_pagina text default 'nhg_10', p_terug int default 7)
 returns jsonb language sql stable set search_path to 'public'
as $f$
  with m as (select least(now(), (p_datum + 1)::timestamp at time zone 'Europe/Amsterdam') as eind),
  w as (select max(o.opgehaald_at) as t from tarief_ophaal o, m where o.pagina = p_pagina and o.fout is null and o.opgehaald_at <= m.eind),
  wv as (select max(o.opgehaald_at) as t from tarief_ophaal o, w
          where o.pagina = p_pagina and o.fout is null
            and o.opgehaald_at <= w.t - make_interval(days => greatest(p_terug, 1)) + interval '6 hours'),
  st as (select distinct on (r.naam) r.naam, r.tarief, r.product, r.vanaf, r.soort
           from tarief_reeks r, w where r.pagina = p_pagina and r.vanaf <= w.t order by r.naam, r.vanaf desc),
  so as (select distinct on (r.naam) r.naam, r.tarief
           from tarief_reeks r, wv where r.pagina = p_pagina and r.vanaf <= wv.t order by r.naam, r.vanaf desc),
  nu as (select s.*, rank() over (order by s.tarief) as rang, count(*) over () as van,
                min(s.tarief) over () as eerste,
                nth_value(s.tarief, 5) over (order by s.tarief rows between unbounded preceding and unbounded following) as vijfde
           from st s where s.tarief is not null),
  oud as (select o.naam, o.tarief, rank() over (order by o.tarief) as rang from so o where o.tarief is not null)
  select jsonb_build_object(
    'pagina', p_pagina,
    'moment', (select t from w),
    'vergelijk', (select t from wv),
    'stand', (select o.stand from tarief_ophaal o, w where o.pagina = p_pagina and o.opgehaald_at = w.t and o.fout is null limit 1),
    'aanbieders', (select count(*) from nu),
    'kop', jsonb_build_array((select min(eerste) from nu), (select min(vijfde) from nu)),
    'laatste', (select jsonb_build_object('at', o.opgehaald_at, 'fout', o.fout) from tarief_ophaal o, m
                 where o.pagina = p_pagina and o.opgehaald_at <= m.eind order by o.opgehaald_at desc limit 1),
    'rijen', coalesce((select jsonb_agg(jsonb_build_object(
        'naam', n.naam, 'label', l.soort, 'tarief', n.tarief, 'product', n.product, 'rang', n.rang, 'van', n.van,
        'tot1', round((n.tarief - n.eerste) * 100), 'tot5', round((n.tarief - n.vijfde) * 100),
        'oud', o.tarief, 'oud_rang', o.rang, 'sinds', n.vanaf,
        'nieuw', (n.soort in ('nieuw', 'terug') and (select t from wv) is not null and n.vanaf > (select t from wv))
      ) order by n.tarief, n.naam)
      from nu n left join oud o on o.naam = n.naam left join eigen_labels l on l.naam = n.naam), '[]'::jsonb))
$f$;

-- ---------- 7. Golvenkaart: per aanbieder de stappen per dag in een periode, met swap en meetmomenten
-- Vorm: {pagina, van, tot, moment, dagen:[{dag, metingen, omlaag, omhoog}], swap:[{datum, swap, stap}],
--        rijen:[{naam, label, nu, eerste, totaal, stappen:[{dag, bp, soort, product, onzeker, van, om}]}]}
-- soort: wijziging | nieuw | weg | terug. product = het laagste product wisselde mee. onzeker = het venster tussen de
-- twee metingen is langer dan 30 uur (bijvoorbeeld het weekeinde vóór 7-12-2026).
create or replace function public.tarief_golven(p_tot date, p_dagen int default 14, p_pagina text default 'nhg_10')
 returns jsonb language sql stable set search_path to 'public'
as $f$
  with g as (select p_tot - least(greatest(p_dagen, 2), 120) + 1 as van,
                    (p_tot - least(greatest(p_dagen, 2), 120) + 1)::timestamp at time zone 'Europe/Amsterdam' as begin_t,
                    least(now(), (p_tot + 1)::timestamp at time zone 'Europe/Amsterdam') as eind),
  r as (select t.*, lag(t.tarief) over w as oud, lag(t.product) over w as oud_product
          from tarief_reeks t where t.pagina = p_pagina window w as (partition by t.naam order by t.vanaf)),
  stap as (select r.naam, (r.vanaf at time zone 'Europe/Amsterdam')::date as dag, r.vanaf, r.vorige, r.soort, r.tarief, r.oud,
                  case when r.soort = 'wijziging' then round((r.tarief - r.oud) * 100) end as bp,
                  (r.soort = 'wijziging' and r.oud_product is distinct from r.product) as product,
                  (r.vorige is not null and r.vanaf - r.vorige > interval '30 hours') as onzeker
             from r, g where r.soort <> 'start' and r.vanaf >= g.begin_t and r.vanaf <= g.eind),
  dagen as (select (o.opgehaald_at at time zone 'Europe/Amsterdam')::date as dag, count(*) filter (where o.fout is null) as metingen
              from tarief_ophaal o, g where o.pagina = p_pagina and o.opgehaald_at >= g.begin_t and o.opgehaald_at <= g.eind group by 1),
  eindstand as (select distinct on (t.naam) t.naam, t.tarief from tarief_reeks t, g
                 where t.pagina = p_pagina and t.vanaf <= g.eind order by t.naam, t.vanaf desc),
  namen as (select naam from eindstand where tarief is not null union select naam from stap),
  per as (select n.naam, l.soort as label, e.tarief as nu,
                 (select min(s.vanaf) from stap s where s.naam = n.naam and s.soort = 'wijziging') as eerste,
                 (select coalesce(sum(s.bp), 0) from stap s where s.naam = n.naam) as totaal,
                 (select coalesce(jsonb_agg(jsonb_build_object('dag', s.dag, 'bp', s.bp, 'soort', s.soort, 'product', s.product,
                          'onzeker', s.onzeker, 'van', s.vorige, 'om', s.vanaf, 'tarief', s.tarief) order by s.vanaf), '[]'::jsonb)
                    from stap s where s.naam = n.naam) as stappen
            from namen n left join eindstand e on e.naam = n.naam left join eigen_labels l on l.naam = n.naam),
  sw as (select s.datum, s.swap10, round((s.swap10 - lag(s.swap10) over (order by s.datum)) * 100) as stap
           from swap_reeks s, g where s.datum >= g.van - 7 and s.datum <= p_tot)
  select jsonb_build_object(
    'pagina', p_pagina, 'van', (select van from g), 'tot', p_tot, 'moment', (select eind from g),
    'dagen', coalesce((select jsonb_agg(jsonb_build_object('dag', d.dag, 'metingen', d.metingen,
               'omlaag', (select count(distinct s.naam) from stap s where s.dag = d.dag and s.bp < 0),
               'omhoog', (select count(distinct s.naam) from stap s where s.dag = d.dag and s.bp > 0)) order by d.dag)
             from dagen d where d.metingen > 0), '[]'::jsonb),
    'swap', coalesce((select jsonb_agg(jsonb_build_object('datum', s.datum, 'swap', s.swap10, 'stap', s.stap) order by s.datum)
             from sw s, g where s.datum >= g.van), '[]'::jsonb),
    'rijen', coalesce((select jsonb_agg(jsonb_build_object('naam', p.naam, 'label', p.label, 'nu', p.nu, 'eerste', p.eerste,
               'totaal', p.totaal, 'stappen', p.stappen)
             order by (p.eerste is null), p.eerste, p.totaal, p.naam) from per p), '[]'::jsonb))
$f$;

-- Rechten: functies krijgen in Postgres standaard execute voor PUBLIC; daarom ook van public intrekken.
revoke execute on function public.peloton(date, text, int) from public, anon;
revoke execute on function public.tarief_golven(date, int, text) from public, anon;
grant execute on function public.peloton(date, text, int) to authenticated;
grant execute on function public.tarief_golven(date, int, text) to authenticated;

-- ---------- 8. Fout in de vergelijking met de vorige stand herstellen (zie boven: 27-11)
-- tarief_wijzigingen: vergelijk met de vorige opgeslagen dag, ongeacht de standdatum.
create or replace function public.tarief_wijzigingen(p_datum date, p_bron text default 'moneywise')
 returns jsonb language sql stable set search_path to 'public'
as $f$
  with pag as (
    select distinct t.pagina, max(t.peil) over (partition by t.pagina) as peil_nu from tarieven t
    where t.datum = p_datum and t.bron = p_bron
  ), vorig as (
    select p.pagina, p.peil_nu,
      (select max(t.datum) from tarieven t where t.bron = p_bron and t.pagina = p.pagina and t.datum < p_datum) as datum_vorig
    from pag p
  ), verschil as (
    select v.pagina, v.peil_nu, n.aanbieder, n.tarief - o.tarief as delta
    from vorig v
    cross join lateral public.tarief_laagste(p_datum, p_bron, v.pagina) n
    join lateral public.tarief_laagste(v.datum_vorig, p_bron, v.pagina) o on o.aanbieder = n.aanbieder
    where v.datum_vorig is not null and n.tarief <> o.tarief
  )
  select coalesce(jsonb_agg(jsonb_build_object(
      'verstrekker', x.naam,
      'richting', case when x.neer and not x.op then 'down' when x.op and not x.neer then 'up' else 'mix' end,
      'tekst', x.tekst, 'datum', x.datum) order by x.naam), '[]'::jsonb)
  from (
    select public.korte_naam(aanbieder) as naam,
      bool_or(delta < 0) as neer, bool_or(delta > 0) as op,
      string_agg(case pagina when 'nhg_5' then 'NHG 5j' when 'nhg_10' then 'NHG 10j' when 'nhg_20' then 'NHG 20j'
                             when 'ltv100_10' then '100% LTV 10j' else pagina end
                 || ' ' || case when delta > 0 then '+' else '−' end || replace(to_char(abs(delta), 'FM0.00'), '.', ','),
                 '; ' order by pagina) as tekst,
      to_char(max(peil_nu), 'DD/MM') as datum
    from verschil group by public.korte_naam(aanbieder)
  ) x
$f$;

-- rente_matrix dag: vergelijk met de vorige opgeslagen dag, ongeacht de standdatum.
create or replace function public.rente_matrix(p_datum date, p_soort text default 'dag')
 returns jsonb language sql stable set search_path to 'public'
as $f$
  with nu as (select max(datum) as d from tarieven where bron = 'moneywise' and datum <= p_datum),
  oud as (
    select case when p_soort = 'week'
      then (select max(t.datum) from tarieven t where t.bron = 'moneywise' and t.datum <= p_datum - 7)
      else (select max(t.datum) from tarieven t, nu where t.bron = 'moneywise' and t.datum < nu.d) end as d
  ),
  a as (select t.naam, t.pagina, t.tarief from tarief_dag t, nu where t.datum = nu.d),
  b as (select t.naam, t.pagina, t.tarief from tarief_dag t, oud where t.datum = oud.d)
  select jsonb_build_object('van', (select d from oud), 'tot', (select d from nu),
    'rijen', coalesce((select jsonb_agg(jsonb_build_object('naam', a.naam, 'pagina', a.pagina, 'tarief', a.tarief,
                         'stap', case when b.tarief is not null then round((a.tarief - b.tarief) * 100) end,
                         'soort', l.soort) order by a.naam, a.pagina)
                       from a left join b on b.naam = a.naam and b.pagina = a.pagina
                       left join eigen_labels l on l.naam = a.naam
                       where (select d from oud) is not null), '[]'::jsonb))
$f$;

-- ---------- 9. Controle: signalen over de nieuwe aanvoer (vervangt run_signalen uit runs.sql)
create or replace function public.run_signalen(p_datum date)
 returns jsonb language plpgsql stable set search_path to 'public'
as $f$
declare s text[] := '{}'; e uuid; n int; rec record; mx date; pl date;
begin
  -- feedrun: WebFetch geweigerd of niet beschikbaar
  for rec in select opmerking from feed_runs
              where datum = p_datum and opmerking ~* '(niet beschikbaar|geweigerd|niet toegestaan)' order by id loop
    s := s || ('feedrun: ' || left(rec.opmerking, 140));
  end loop;
  -- dagrun: berichten uit het eigen onderzoek (niet uit de feeds)
  select id into e from editions where soort = 'dag' and datum = p_datum;
  if e is not null then
    select count(*) into n from items where edition_id = e and coalesce(herkomst, '') <> 'feed';
    if n = 0 then s := s || 'dagrun: 0 eigen berichten (alle berichten komen uit de feeds)'::text; end if;
  end if;
  -- tarieven: elke pagina hoort vandaag opgeslagen te zijn; Moneywise mag niet ouder zijn dan 3 dagen
  for rec in select * from (values ('moneywise','nhg_5'),('moneywise','nhg_10'),('moneywise','nhg_20'),('moneywise','ltv100_10'),
                                   ('argenta','nhg_10'),('argenta','ltv100_10'),('vista','nhg_10'),('vista','ltv100_10')) v(bron, pagina) loop
    select max(peil) into pl from tarieven t where t.datum = p_datum and t.bron = rec.bron and t.pagina = rec.pagina;
    if pl is null then
      select max(peil) into mx from tarieven t where t.bron = rec.bron and t.pagina = rec.pagina;
      s := s || format('tarieven: %s %s niet opgeslagen (niet gelezen of verouderde pagina; laatste stand %s)',
                       rec.bron, rec.pagina, coalesce(to_char(mx, 'DD-MM'), 'geen'));
    elsif rec.bron = 'moneywise' and pl < p_datum - 3 then
      s := s || format('tarieven: moneywise %s stand %s is ouder dan 3 dagen', rec.pagina, to_char(pl, 'DD-MM'));
    end if;
  end loop;
  -- tarieven uit de database (tarieven_ophalen, 3x per dag): laatste meting van die dag per pagina
  if not exists (select 1 from tarief_ophaal where bron = 'database' and (opgehaald_at at time zone 'Europe/Amsterdam')::date = p_datum) then
    s := s || 'tarieven: geen meting door de database op deze dag (pg_cron tarieven-ophalen)'::text;
  end if;
  for rec in select x.pagina, x.fout, x.opgehaald_at from (
               select distinct on (o.pagina) o.* from tarief_ophaal o
                where o.bron = 'database' and (o.opgehaald_at at time zone 'Europe/Amsterdam')::date = p_datum
                order by o.pagina, o.opgehaald_at desc) x where x.fout is not null loop
    s := s || format('tarieven: database-meting %s om %s mislukt (%s)', rec.pagina,
                     to_char(rec.opgehaald_at at time zone 'Europe/Amsterdam', 'HH24:MI'), left(rec.fout, 100));
  end loop;
  -- swap: laatste slot hoort hooguit 4 dagen oud te zijn
  select max(datum) into mx from swap_reeks;
  if mx is null or mx < p_datum - 4 then
    s := s || format('swap: laatste slotkoers in swap_reeks is %s', coalesce(to_char(mx, 'DD-MM'), 'geen'));
  end if;
  return to_jsonb(s);
end $f$;
revoke execute on function public.run_signalen(date) from anon, authenticated;

-- ---------- 10. Eenmalig: reeks opbouwen uit de dagstanden van de dagrun (23-11 t/m vandaag)
-- Moment = 07:30 Amsterdam op die datum (de dagrun slaat rond die tijd op). Alleen als de reeks nog leeg is.
do $b$
declare d date; pg text; rijen jsonb; moment timestamptz; st date; n int;
begin
  if exists (select 1 from public.tarief_reeks) then return; end if;
  for d in select distinct datum from public.tarieven where bron = 'moneywise' order by 1 loop
    moment := (d + time '07:30') at time zone 'Europe/Amsterdam';
    foreach pg in array array['nhg_5', 'nhg_10', 'nhg_20', 'ltv100_10'] loop
      select jsonb_agg(jsonb_build_array(x.naam, x.tarief, x.product)), max(t.st), max(t.n)
        into rijen, st, n
        from (select jsonb_agg(jsonb_build_array(aanbieder, product, tarief)) as regels, max(peil) as st, count(*) as n
                from public.tarieven where datum = d and bron = 'moneywise' and pagina = pg) t
        cross join lateral public.tarief_laagste_regels(t.regels) x;
      if rijen is null then continue; end if;
      insert into public.tarief_ophaal (opgehaald_at, pagina, stand, verwacht, gevonden, aanbieders, wijzigingen, dagstand, bron)
      values (moment, pg, st, n, n, jsonb_array_length(rijen),
              public.tarief_reeks_verwerk(pg, rijen, moment, st, 'dagrun'), true, 'dagrun');
    end loop;
  end loop;
end $b$;

-- Swap: eerst de slotkoersen uit de kerncijfers (alleen handelsdagen), daarna BlueGamma zelf
insert into public.swap_reeks (datum, swap10, bron, opgehaald_at)
select distinct on (k.swap_slot) k.swap_slot, k.swap10, 'kerncijfers', k.created_at
  from public.kerncijfers k
 where k.swap_slot is not null and k.swap10 is not null and extract(isodow from k.swap_slot) <= 5
 order by k.swap_slot, k.datum desc
on conflict (datum) do nothing;
select public.swap_bijwerken();

-- ---------- 11. Inplannen: 05:40, 11:40 en 16:40 UTC (06:40, 12:40, 17:40 Amsterdam in de winter), elke dag.
-- kerncijfers-schaduw (05:45) en de dagrun (07:10) lezen de pagina's daarna uit de cache.
select cron.unschedule('tarieven-ophalen') where exists (select 1 from cron.job where jobname = 'tarieven-ophalen');
select cron.schedule('tarieven-ophalen', '40 5,11,16 * * *', $c$select public.tarieven_ophalen()$c$);

-- Positie van de eigen en gevolgde labels op Moneywise (website-blok "Positie op Moneywise" en het rentepaneel van de weekmail).
-- Laatste meting van de dag (via peloton), met oud_rang/oud/stap t.o.v. dezelfde dag vorige week.
-- tot1/tot5 = bp duurder dan #1/#5. Geen rijen -> terugval op onze_positie_dag (voorkant.sql).
create or replace function public.onze_positie(p_datum date)
 returns jsonb
 language sql
 stable
 set search_path to 'public'
as $function$
  with pg(pagina) as (values ('nhg_5'), ('nhg_10'), ('nhg_20'), ('ltv100_10')),
  pel as (select pg.pagina, public.peloton(p_datum, pg.pagina, 7) as j from pg),
  x as (select pel.pagina, pel.j, e from pel, jsonb_array_elements(coalesce(pel.j -> 'rijen', '[]'::jsonb)) e),
  rij as (
    select jsonb_agg(jsonb_build_object(
        'naam', l.naam, 'soort', l.soort, 'pagina', x.pagina, 'tarief', (x.e ->> 'tarief')::numeric,
        'rang', (x.e ->> 'rang')::int, 'van', (x.e ->> 'van')::int, 'tot1', (x.e ->> 'tot1')::int, 'tot5', (x.e ->> 'tot5')::int,
        'oud_rang', (x.e ->> 'oud_rang')::int, 'oud', (x.e ->> 'oud')::numeric,
        'stap', round(((x.e ->> 'tarief')::numeric - (x.e ->> 'oud')::numeric) * 100)
      ) order by l.volgorde, x.pagina) as r,
      max((x.j ->> 'moment')::timestamptz) as moment, min((x.j ->> 'vergelijk')::timestamptz) as vergelijk
    from x join eigen_labels l on l.naam = x.e ->> 'naam')
  select case when (select r from rij) is null then public.onze_positie_dag(p_datum)
    else jsonb_build_object('datum', ((select moment from rij) at time zone 'Europe/Amsterdam')::date,
      'moment', (select moment from rij), 'vergelijk', (select vergelijk from rij), 'rijen', (select r from rij)) end
$function$;
revoke all on function public.onze_positie(date) from public, anon;
grant execute on function public.onze_positie(date) to authenticated, service_role;
