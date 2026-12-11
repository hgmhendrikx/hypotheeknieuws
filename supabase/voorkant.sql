-- Voorkant (sinds 6-12-2026): database-functies voor de website.
-- Eén naam per aanbieder, eigen labels in een tabel, positie en rentematrix uit de tarieven,
-- zoeken, binnenkort, verantwoording en eerdere topberichten.
-- Alles is security invoker: de website leest als ingelogde gebruiker, RLS blijft gelden.

set local hm.onderhoud = 'aan';

-- ---------- 1. Eén weergavenaam per aanbieder
create or replace function public.weergavenaam(a text)
 returns text language sql immutable set search_path to 'public'
as $f$
  select case
    when a ~* '^\s*rabobank' then 'Rabobank'
    when a ~* '^\s*syntrus' then 'Syntrus'
    when a ~* '^\s*(cb|centraal beheer.*)\s*$' then 'Centraal Beheer'
    when a ~* '^\s*nationale.nederlanden' then 'Nationale-Nederlanden'
    when a ~* '^\s*conneqt' then 'Conneqt'
    else public.korte_naam(a) end
$f$;

-- Namen in een top 5 ([[naam, tarief], ...]) gelijktrekken
create or replace function public.top5_normaliseer(p jsonb)
 returns jsonb language sql immutable set search_path to 'public'
as $f$
  select case when p is null or jsonb_typeof(p) <> 'array' then p else (
    select coalesce(jsonb_agg(case when jsonb_typeof(e) = 'array' and e->>0 is not null
                                   then jsonb_set(e, '{0}', to_jsonb(public.weergavenaam(e->>0))) else e end
                              order by o), '[]'::jsonb)
    from jsonb_array_elements(p) with ordinality x(e, o)) end
$f$;

-- Verstrekkers in rente_wijzigingen ([{verstrekker, ...}]) gelijktrekken
create or replace function public.rw_normaliseer(p jsonb)
 returns jsonb language sql immutable set search_path to 'public'
as $f$
  select case when p is null or jsonb_typeof(p) <> 'array' then p else (
    select coalesce(jsonb_agg(case when jsonb_typeof(e) = 'object' and e ? 'verstrekker'
                                   then jsonb_set(e, '{verstrekker}', to_jsonb(public.weergavenaam(e->>'verstrekker'))) else e end
                              order by o), '[]'::jsonb)
    from jsonb_array_elements(p) with ordinality x(e, o)) end
$f$;

create or replace function public.kerncijfers_namen()
 returns trigger language plpgsql set search_path to 'public'
as $f$
begin
  new.top5_nhg := public.top5_normaliseer(new.top5_nhg);
  new.top5_ltv := public.top5_normaliseer(new.top5_ltv);
  return new;
end $f$;

create or replace function public.editions_namen()
 returns trigger language plpgsql set search_path to 'public'
as $f$
begin
  new.rente_wijzigingen := public.rw_normaliseer(new.rente_wijzigingen);
  return new;
end $f$;

drop trigger if exists kerncijfers_namen on public.kerncijfers;
create trigger kerncijfers_namen before insert or update on public.kerncijfers
  for each row execute function public.kerncijfers_namen();
drop trigger if exists editions_namen on public.editions;
create trigger editions_namen before insert or update on public.editions
  for each row execute function public.editions_namen();

-- Bestaande rijen eenmalig gelijktrekken (de triggers doen het werk)
update public.kerncijfers set top5_nhg = top5_nhg
 where top5_nhg is distinct from public.top5_normaliseer(top5_nhg) or top5_ltv is distinct from public.top5_normaliseer(top5_ltv);
update public.editions set rente_wijzigingen = rente_wijzigingen
 where rente_wijzigingen is distinct from public.rw_normaliseer(rente_wijzigingen);

-- ---------- 2. Eigen labels en gevolgde aanbieders (kleur op de site)
create table if not exists public.eigen_labels (
  naam text primary key,                                    -- weergavenaam
  soort text not null check (soort in ('eigen', 'volgen')), -- eigen = groen, volgen = blauw
  volgorde int not null default 9
);
alter table public.eigen_labels enable row level security;
drop policy if exists "ingelogd leest eigen_labels" on public.eigen_labels;
create policy "ingelogd leest eigen_labels" on public.eigen_labels for select to authenticated using (true);
insert into public.eigen_labels (naam, soort, volgorde) values
  ('Centraal Beheer', 'eigen', 1), ('Syntrus', 'eigen', 2), ('Attens', 'eigen', 3),
  ('Argenta', 'volgen', 4), ('Vista', 'volgen', 5)
on conflict (naam) do nothing;

-- ---------- 3. Laagste reguliere tarief per aanbieder per dag (Moneywise, zonder groene producten)
create or replace view public.tarief_dag with (security_invoker = true) as
  select t.datum, t.pagina, public.weergavenaam(t.aanbieder) as naam, min(t.tarief) as tarief, max(t.peil) as peil
  from public.tarieven t
  where t.bron = 'moneywise' and t.product !~* '(groen|energielabel|duurza)'
  group by 1, 2, 3;
revoke all on public.tarief_dag from anon;
grant select on public.tarief_dag to authenticated;

-- Oude positielogica (ochtendstand tarief_dag, stap t.o.v. vorige dag). Sinds 11-12-2026 alleen nog terugval:
-- de geldende public.onze_positie staat in peloton.sql (laatste meting, plek t.o.v. vorige week).
create or replace function public.onze_positie_dag(p_datum date)
 returns jsonb language sql stable set search_path to 'public'
as $f$
  with d as (select max(datum) as nu from tarieven where bron = 'moneywise' and datum <= p_datum),
  v as (select max(t.datum) as vorig from tarieven t, d where t.bron = 'moneywise' and t.datum < d.nu),
  r as (
    select t.pagina, t.naam, t.tarief,
      rank() over w as rang, count(*) over w2 as van,
      min(t.tarief) over w2 as eerste,
      nth_value(t.tarief, 5) over (partition by t.pagina order by t.tarief rows between unbounded preceding and unbounded following) as vijfde
    from tarief_dag t, d where t.datum = d.nu
    window w as (partition by t.pagina order by t.tarief), w2 as (partition by t.pagina)
  ),
  o as (select t.pagina, t.naam, t.tarief from tarief_dag t, v where t.datum = v.vorig)
  select jsonb_build_object(
    'datum', (select nu from d),
    'rijen', coalesce((
      select jsonb_agg(jsonb_build_object(
        'naam', l.naam, 'soort', l.soort, 'pagina', r.pagina, 'tarief', r.tarief, 'rang', r.rang, 'van', r.van,
        'tot1', round((r.tarief - r.eerste) * 100), 'tot5', round((r.tarief - r.vijfde) * 100),
        'stap', round((r.tarief - o.tarief) * 100)) order by l.volgorde, r.pagina)
      from eigen_labels l join r on r.naam = l.naam left join o on o.naam = r.naam and o.pagina = r.pagina), '[]'::jsonb))
$f$;

-- Rentematrix: per aanbieder en scenario het tarief en de stap in bp.
-- dag: vergeleken met de vorige stand met een oudere peildatum (zelfde regel als tarief_wijzigingen)
-- week: vergeleken met de stand van 7 dagen eerder
create or replace function public.rente_matrix(p_datum date, p_soort text default 'dag')
 returns jsonb language sql stable set search_path to 'public'
as $f$
  with nu as (select max(datum) as d from tarieven where bron = 'moneywise' and datum <= p_datum),
  oud as (
    select case when p_soort = 'week'
      then (select max(t.datum) from tarieven t where t.bron = 'moneywise' and t.datum <= p_datum - 7)
      else (select max(t.datum) from tarieven t, nu where t.bron = 'moneywise' and t.datum < nu.d
              and t.peil < (select max(x.peil) from tarieven x where x.bron = 'moneywise' and x.datum = nu.d)) end as d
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

-- ---------- 4. Kerncijfers: verouderde waarden markeren, 23-11 herstellen uit de tarieven
alter table public.kerncijfers add column if not exists verouderd text[] not null default '{}';
comment on column public.kerncijfers.verouderd is 'Velden die uit een verouderde bronpagina kwamen; de grafieken slaan ze over.';
-- 12-11 en 18-11: top 5 NHG kwam uit een verouderde Moneywise-pagina (zelfde stand als begin november)
update public.kerncijfers set verouderd = array['top5_nhg'] where datum in ('2026-11-12', '2026-11-18');
-- 23-11: top 5 NHG opnieuw berekend uit de opgeslagen tarieven van die dag
update public.kerncijfers k set top5_nhg = x.t5
  from (select public.top5_uit_regels(jsonb_agg(jsonb_build_array(aanbieder, product, tarief))) as t5
        from public.tarieven where datum = '2026-11-23' and bron = 'moneywise' and pagina = 'nhg_10') x
 where k.datum = '2026-11-23' and x.t5 is not null and jsonb_array_length(x.t5) = 5;

-- ---------- 5. Zoeken: volledige tekst over kop, zin, categorie, waarom en impact
create index if not exists items_zoek2_idx on public.items using gin (
  to_tsvector('dutch'::regconfig, coalesce(kop, '') || ' ' || zin || ' ' || coalesce(categorie, '') || ' '
                                  || coalesce(waarom, '') || ' ' || coalesce(impact, '')));

create or replace function public.zoek_items(p_q text, p_n int default 60)
 returns table (id bigint, sectie text, categorie text, kop text, zin text, waarom text, impact text, labels text[],
                bron_naam text, bron_url text, nieuws_datum date, datum date, soort text, rang real)
 language sql stable set search_path to 'public'
as $f$
  with q as (select websearch_to_tsquery('dutch', left(coalesce(p_q, ''), 200)) as q, '%' || left(btrim(coalesce(p_q, '')), 100) || '%' as l),
  hit as (
    select i.*, e.datum as ed_datum, e.soort as ed_soort,
      ts_rank(to_tsvector('dutch'::regconfig, coalesce(i.kop, '') || ' ' || i.zin || ' ' || coalesce(i.categorie, '') || ' '
                                              || coalesce(i.waarom, '') || ' ' || coalesce(i.impact, '')), q.q) as rk
    from items i join editions e on e.id = i.edition_id, q
    where length(btrim(coalesce(p_q, ''))) >= 2 and (
      to_tsvector('dutch'::regconfig, coalesce(i.kop, '') || ' ' || i.zin || ' ' || coalesce(i.categorie, '') || ' '
                                      || coalesce(i.waarom, '') || ' ' || coalesce(i.impact, '')) @@ q.q
      or i.zin ilike q.l or i.kop ilike q.l)
  ),
  uniek as (  -- hetzelfde bericht staat vaak in een dag- en een weekeditie: toon het één keer, bij voorkeur de dag
    select distinct on (md5(h.zin)) h.* from hit h order by md5(h.zin), (h.ed_soort = 'dag') desc, h.ed_datum desc
  )
  select u.id, u.sectie, u.categorie, u.kop, u.zin, u.waarom, u.impact, u.labels, u.bron_naam, u.bron_url, u.nieuws_datum,
         u.ed_datum, u.ed_soort, u.rk
  from uniek u order by u.ed_datum desc, u.rk desc limit least(greatest(coalesce(p_n, 60), 1), 200)
$f$;

-- ---------- 6. Binnenkort: komende data uit de agenda van de weekedities en de kalender
create table if not exists public.kalender (
  id bigint generated always as identity primary key,
  datum date not null,
  instantie text,
  tekst text not null,
  labels text[] not null default '{}',
  bron_url text,
  created_at timestamptz not null default now()
);
alter table public.kalender enable row level security;
drop policy if exists "ingelogd leest kalender" on public.kalender;
create policy "ingelogd leest kalender" on public.kalender for select to authenticated using (true);

-- "17/12" bij peildatum 6-12-2026 -> 2026-12-17; "5/1" -> 2027-01-05. Ongeldig -> null.
create or replace function public.dm_datum(p text, p_ref date)
 returns date language plpgsql immutable set search_path to 'public'
as $f$
declare m text[]; d date;
begin
  m := regexp_match(btrim(coalesce(p, '')), '^(\d{1,2})[/-](\d{1,2})(?:[/-](\d{2,4}))?$');
  if m is null then return null; end if;
  if m[3] is not null then
    return make_date(case when length(m[3]) = 2 then 2000 + m[3]::int else m[3]::int end, m[2]::int, m[1]::int);
  end if;
  d := make_date(extract(year from p_ref)::int, m[2]::int, m[1]::int);
  if d < p_ref - 180 then d := d + interval '1 year'; end if;
  return d;
exception when others then return null;
end $f$;

create or replace function public.binnenkort(p_datum date, p_dagen int default 45)
 returns jsonb language sql stable set search_path to 'public'
as $f$
  with bron as (
    select e.datum as ed, public.dm_datum(x->>'datum', e.datum) as dt, x->>'instantie' as instantie, x->>'tekst' as tekst,
           coalesce(array(select jsonb_array_elements_text(x->'labels')), '{}') as labels
    from editions e, jsonb_array_elements(coalesce(e.agenda, '[]'::jsonb) || coalesce(e.vooruitblik, '[]'::jsonb)) x
    where e.soort = 'week' and e.datum between p_datum - 35 and p_datum and jsonb_typeof(x) = 'object'
    union all
    select k.created_at::date, k.datum, k.instantie, k.tekst, k.labels from kalender k
  ),
  uniek as (
    select distinct on (dt, coalesce(instantie, left(tekst, 30))) * from bron
    where dt between p_datum and p_datum + p_dagen and tekst is not null
    order by dt, coalesce(instantie, left(tekst, 30)), ed desc
  )
  select coalesce(jsonb_agg(jsonb_build_object('datum', dt, 'instantie', instantie, 'tekst', tekst, 'labels', labels) order by dt), '[]'::jsonb)
  from (select * from uniek order by dt limit 8) u
$f$;

-- ---------- 7. Verantwoording onder een dageditie
create or replace function public.verantwoording(p_datum date)
 returns jsonb language sql stable set search_path to 'public'
as $f$
  select jsonb_build_object(
    'beoordeeld', (select count(*) from feed_ruw f
                    where (f.verwerkt_at at time zone 'Europe/Amsterdam')::date = p_datum and f.uitkomst !~* '^geen trefwoord'),
    'bronnen', (select count(distinct f.bron_id) from feed_ruw f
                    where (f.verwerkt_at at time zone 'Europe/Amsterdam')::date = p_datum and f.uitkomst !~* '^geen trefwoord'),
    'opgenomen', (select count(*) from items i join editions e on e.id = i.edition_id where e.soort = 'dag' and e.datum = p_datum),
    'bijgewerkt', (select max(i.created_at) from items i join editions e on e.id = i.edition_id where e.soort = 'dag' and e.datum = p_datum))
$f$;

-- ---------- 8. Topberichten van de vorige dagedities (voor "Eerder")
create or replace function public.eerdere_top(p_datum date, p_n int default 3)
 returns jsonb language sql stable set search_path to 'public'
as $f$
  with ed as (select id, datum from editions where soort = 'dag' and datum < p_datum order by datum desc limit least(greatest(p_n, 1), 10))
  select coalesce(jsonb_agg(jsonb_build_object('datum', ed.datum, 'id', i.id, 'kop', i.kop, 'zin', i.zin, 'labels', i.labels)
                            order by ed.datum desc, i.positie), '[]'::jsonb)
  from ed join items i on i.edition_id = ed.id and i.sectie = 'top'
$f$;

-- Rechten: alleen ingelogde gebruikers
revoke execute on function public.onze_positie_dag(date), public.rente_matrix(date, text), public.zoek_items(text, int),
  public.binnenkort(date, int), public.verantwoording(date), public.eerdere_top(date, int) from public, anon;
grant execute on function public.onze_positie_dag(date), public.rente_matrix(date, text), public.zoek_items(text, int),
  public.binnenkort(date, int), public.verantwoording(date), public.eerdere_top(date, int) to authenticated;
