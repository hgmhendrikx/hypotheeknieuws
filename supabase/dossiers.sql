-- Dossiers (sinds 7-12-2026): verhaallijnen die over weken doorlopen
--
-- Een dossier bundelt alle berichten over één onderwerp (bijvoorbeeld "Normen en NHG 2027") met:
--   * kern, stand van zaken, duiding ("wat betekent het voor ons"), open vragen en spelers;
--   * momenten: besluiten, deadlines en data die eraan komen (de tijdlijn);
--   * de gekoppelde berichten, elk met een rol (besluit, standpunt, cijfers, aankondiging, ontwikkeling).
--
-- Koppelen gebeurt zonder AI: elk dossier heeft een zoekregel (regex op kop, zin en categorie). Een trigger op
-- items koppelt elk nieuw of gewijzigd bericht direct. Handmatige correcties staan in dossier_items met
-- bron 'hand' of uitgesloten = true; de regel overschrijft die niet. Het weekoverzicht (vrijdag) werkt de stand,
-- duiding, open vragen en momenten bij via dossier_bijwerken(jsonb) (zie runs/weekoverzicht.md, AANVULLING DOSSIERS).
-- Website: tabblad Dossiers (dossiers_lijst(), dossier_detail(slug)) en een dossierlabel bij berichten.
-- De inhoud (de 12 dossiers, zoekregels, teksten, momenten en handmatige correcties van 7-12-2026) staat alleen in de
-- database, niet in deze openbare repo.

set local hm.onderhoud = 'aan';

-- ---------- 1. Tabellen
create table if not exists public.dossiers (
  id bigint generated always as identity primary key,
  slug text not null unique check (slug ~ '^[a-z0-9-]{2,40}$'),
  titel text not null,
  kern text not null,                         -- waar gaat het om, één zin
  stand text,                                 -- stand van zaken
  betekenis text,                             -- duiding: wat betekent het voor ons
  open_vragen text[] not null default '{}',
  spelers text[] not null default '{}',
  labels text[] not null default '{}',
  status text not null default 'loopt' check (status in ('loopt', 'besloten', 'rustig', 'gesloten')),
  regel text,                                 -- regex voor automatisch koppelen (kop, zin, categorie)
  volgorde int not null default 9,
  actief boolean not null default true,
  stand_bijgewerkt timestamptz,
  stand_door text,
  created_at timestamptz not null default now()
);

create table if not exists public.dossier_items (
  dossier_id bigint not null references public.dossiers(id) on delete cascade,
  item_id bigint not null references public.items(id) on delete cascade,
  bron text not null default 'regel' check (bron in ('regel', 'hand', 'run')),
  uitgesloten boolean not null default false,
  rol text not null default 'ontwikkeling' check (rol in ('besluit', 'standpunt', 'cijfers', 'aankondiging', 'ontwikkeling')),
  created_at timestamptz not null default now(),
  primary key (dossier_id, item_id)
);
create index if not exists dossier_items_item on public.dossier_items (item_id);

create table if not exists public.dossier_momenten (
  id bigint generated always as identity primary key,
  dossier_id bigint not null references public.dossiers(id) on delete cascade,
  datum date not null,
  datum_label text,                           -- voor een onzekere datum: "maart 2027", "eind 2028"
  titel text not null,
  soort text not null default 'besluit' check (soort in ('besluit', 'ingang', 'deadline', 'stemming', 'publicatie', 'bijeenkomst', 'aankondiging', 'horizon')),
  zeker boolean not null default true,
  item_id bigint references public.items(id) on delete set null,
  bron_url text,
  created_at timestamptz not null default now(),
  unique (dossier_id, datum, titel)
);

alter table public.dossiers enable row level security;
alter table public.dossier_items enable row level security;
alter table public.dossier_momenten enable row level security;
drop policy if exists "ingelogd leest dossiers" on public.dossiers;
drop policy if exists "ingelogd leest dossier_items" on public.dossier_items;
drop policy if exists "ingelogd leest dossier_momenten" on public.dossier_momenten;
create policy "ingelogd leest dossiers" on public.dossiers for select to authenticated using (true);
create policy "ingelogd leest dossier_items" on public.dossier_items for select to authenticated using (true);
create policy "ingelogd leest dossier_momenten" on public.dossier_momenten for select to authenticated using (true);
revoke insert, update, delete, truncate on public.dossiers, public.dossier_items, public.dossier_momenten from anon, authenticated;

-- ---------- 2. Rol van een bericht in een dossier (zonder AI; het weekoverzicht kan de rol aanpassen)
create or replace function public.dossier_rol(p_kop text, p_zin text)
 returns text language sql immutable set search_path to 'public'
as $f$
  select case
    when t ~* '(\mbesl(uit|oten)\M|aangenomen|neemt [^.]{0,40}\maan\M|handhaaft|ongewijzigd|trekt [^.]{0,40}\min\M|treedt in werking|(vanaf|per) 1 januari|beperkt|perkt [^.]{0,20}in|houdt [^.]{0,40}gelijk|overgenomen|neemt [^.]{0,80}\mover\M|verkoopt|dragen [^.]{0,40}voor|stapt [^.]{0,20}op)' then 'besluit'
    when t ~* '(pleit|vraagt|roept|kritiek|bekritiseert|waarschuwt|stelt dat|vindt|wijst op|benadrukt|ziet geen)' then 'standpunt'
    when t ~* '(\d+([.,]\d+)? ?(procent|%|miljard|miljoen)|\d{1,3}\.\d{3})' then 'cijfers'
    when t ~* '(kondigt|lanceert|introduceert|\mwil\M|gaat [^.]{0,40}(onderzoek|invoeren|wijzigen|lanceren)|consulteert|start)' then 'aankondiging'
    else 'ontwikkeling' end
  from (select coalesce(p_kop, '') || ' ' || coalesce(p_zin, '') as t) x
$f$;

-- ---------- 3. Koppelen: één bericht tegen alle zoekregels; trigger op items
create or replace function public.dossier_koppel(p_item bigint)
 returns int language plpgsql set search_path to 'public'
as $f$
declare n int;
begin
  insert into dossier_items (dossier_id, item_id, bron, rol)
  select d.id, i.id, 'regel', public.dossier_rol(i.kop, i.zin)
    from items i, dossiers d
   where i.id = p_item and d.actief and d.regel is not null
     and (coalesce(i.kop, '') || ' ' || i.zin || ' ' || coalesce(i.categorie, '')) ~* d.regel
  on conflict (dossier_id, item_id) do nothing;
  get diagnostics n = row_count;
  return n;
end $f$;

create or replace function public.items_dossiers()
 returns trigger language plpgsql set search_path to 'public'
as $f$
begin
  perform public.dossier_koppel(new.id);
  return null;
end $f$;
drop trigger if exists items_dossiers on public.items;
create trigger items_dossiers after insert or update of kop, zin on public.items
  for each row execute function public.items_dossiers();

-- Zoekregel van één dossier opnieuw toepassen op het hele archief (na het aanpassen van de regel)
create or replace function public.dossier_regel_toepassen(p_slug text)
 returns int language plpgsql set search_path to 'public'
as $f$
declare n int;
begin
  insert into dossier_items (dossier_id, item_id, bron, rol)
  select d.id, i.id, 'regel', public.dossier_rol(i.kop, i.zin)
    from items i, dossiers d
   where d.slug = p_slug and d.regel is not null
     and (coalesce(i.kop, '') || ' ' || i.zin || ' ' || coalesce(i.categorie, '')) ~* d.regel
  on conflict (dossier_id, item_id) do nothing;
  get diagnostics n = row_count;
  return n;
end $f$;

-- ---------- 4. Lezen voor de website
-- Overzicht: per dossier de kern, activiteit per week (12 weken), eerstvolgende moment en het aantal berichten
-- dat na de laatste stand van zaken binnenkwam.
-- Volgorde (sinds 7-12-2026, middag): score = aantal berichten + 3 per bericht van de afgelopen 7 dagen (nieuwsdatum),
-- daarna het laatste bericht. Zo staan grote dossiers vooraan, maar komt een dossier met nieuws deze week naar voren.
create or replace function public.dossiers_lijst()
 returns jsonb language sql stable set search_path to 'public'
as $f$
  with di as (  -- elk bericht één keer (dag- en weekeditie delen dezelfde zin)
    select distinct on (x.dossier_id, md5(i.zin)) x.dossier_id, i.id, i.kop, i.zin, i.nieuws_datum, i.created_at
      from dossier_items x join items i on i.id = x.item_id join editions e on e.id = i.edition_id
     where not x.uitgesloten
     order by x.dossier_id, md5(i.zin), (e.soort = 'dag') desc, i.id),
  wk as (select generate_series(0, 11) as w)
  select coalesce(jsonb_agg(jsonb_build_object(
      'slug', d.slug, 'titel', d.titel, 'kern', d.kern, 'labels', d.labels, 'status', d.status, 'spelers', d.spelers,
      'stand_bijgewerkt', d.stand_bijgewerkt,
      'n', (select count(*) from di where di.dossier_id = d.id),
      'n7', (select count(*) from di where di.dossier_id = d.id and di.nieuws_datum > current_date - 7),
      'score', (select count(*) + 3 * count(*) filter (where di.nieuws_datum > current_date - 7) from di where di.dossier_id = d.id),
      'eerste', (select min(nieuws_datum) from di where di.dossier_id = d.id),
      'laatste', (select max(nieuws_datum) from di where di.dossier_id = d.id),
      'nieuw_na_stand', (select count(*) from di where di.dossier_id = d.id and d.stand_bijgewerkt is not null and di.created_at > d.stand_bijgewerkt),
      'weken', (select jsonb_agg((select count(*) from di where di.dossier_id = d.id
                  and di.nieuws_datum >= date_trunc('week', current_date)::date - 7 * (11 - wk.w)
                  and di.nieuws_datum <  date_trunc('week', current_date)::date - 7 * (10 - wk.w)) order by wk.w) from wk),
      'recent', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'datum', r.nieuws_datum, 'kop', coalesce(r.kop, left(r.zin, 90)))), '[]'::jsonb)
                   from (select * from di where di.dossier_id = d.id order by nieuws_datum desc, id desc limit 2) r),
      'volgende', (select jsonb_build_object('datum', m.datum, 'label', m.datum_label, 'titel', m.titel, 'soort', m.soort, 'zeker', m.zeker)
                     from dossier_momenten m where m.dossier_id = d.id and m.datum > current_date order by m.datum limit 1)
    ) order by sc.score desc, sc.laatste desc nulls last, d.titel), '[]'::jsonb)
  from dossiers d
  cross join lateral (select count(*) + 3 * count(*) filter (where di.nieuws_datum > current_date - 7) as score, max(di.nieuws_datum) as laatste
                        from di where di.dossier_id = d.id) sc
  where d.actief
$f$;

-- Eén dossier: alles voor de dossierpagina
create or replace function public.dossier_detail(p_slug text)
 returns jsonb language sql stable set search_path to 'public'
as $f$
  with d as (select * from dossiers where slug = p_slug and actief),
  di as (
    select distinct on (md5(i.zin)) i.id, i.kop, i.zin, i.waarom, i.impact, i.labels, i.categorie, i.sectie, i.bron_naam, i.bron_url,
           i.nieuws_datum, i.created_at, e.datum as ed_datum, e.soort as ed_soort, x.rol, x.bron as koppeling
      from d join dossier_items x on x.dossier_id = d.id and not x.uitgesloten
      join items i on i.id = x.item_id join editions e on e.id = i.edition_id
     order by md5(i.zin), (e.soort = 'dag') desc, i.id)
  select case when not exists (select 1 from d) then null else jsonb_build_object(
    'dossier', (select to_jsonb(d) - 'regel' - 'id' from d),
    'items', coalesce((select jsonb_agg(to_jsonb(di) order by di.nieuws_datum, di.id) from di), '[]'::jsonb),
    'momenten', coalesce((select jsonb_agg(jsonb_build_object('datum', m.datum, 'label', m.datum_label, 'titel', m.titel, 'soort', m.soort,
                   'zeker', m.zeker, 'item_id', m.item_id, 'bron_url', m.bron_url) order by m.datum, m.id)
                  from dossier_momenten m, d where m.dossier_id = d.id), '[]'::jsonb),
    -- stemmen: LinkedIn-posts van gevolgde bestuurders die onder de zoekregel vallen
    'linkedin', coalesce((select jsonb_agg(jsonb_build_object('auteur', p.auteur, 'functie', p.functie, 'bedrijf', p.bedrijf, 'kern', p.kern,
                   'post_datum', p.post_datum, 'post_url', p.post_url) order by p.post_datum desc)
                  from linkedin_posts p, d where d.regel is not null and (coalesce(p.kern, '') || ' ' || coalesce(p.thema, '')) ~* d.regel), '[]'::jsonb),
    -- verwante dossiers: delen berichten
    'verwant', coalesce((select jsonb_agg(jsonb_build_object('slug', o.slug, 'titel', o.titel, 'n', o.n) order by o.n desc)
                  from (select d2.slug, d2.titel, count(*) as n
                          from d join dossier_items a on a.dossier_id = d.id and not a.uitgesloten
                          join dossier_items b on b.item_id = a.item_id and b.dossier_id <> d.id and not b.uitgesloten
                          join dossiers d2 on d2.id = b.dossier_id and d2.actief
                         group by d2.slug, d2.titel) o), '[]'::jsonb)
  ) end
$f$;

-- ---------- 5. Bijwerken door het weekoverzicht (alleen voor de runs)
-- Invoer: {"slug":"normen-2027","stand":"...","betekenis":"...","open_vragen":["..."],"spelers":["..."],
--          "status":"loopt","momenten":[{"datum":"2027-01-01","label":null,"titel":"...","soort":"ingang","zeker":true,"item_id":123}],
--          "koppel":[123,124],"ontkoppel":[125],"rollen":{"123":"besluit"},"door":"weekoverzicht 11-12-2026"}
-- Alleen bekende sleutels worden gebruikt; teksten worden ingekort; ontkoppelen zet uitgesloten = true.
create or replace function public.dossier_bijwerken(p jsonb)
 returns jsonb language plpgsql set search_path to 'public'
as $f$
declare d dossiers; m jsonb; k text; n_m int := 0; n_k int := 0; n_o int := 0;
begin
  select * into d from dossiers where slug = p->>'slug';
  if d.id is null then return jsonb_build_object('fout', 'onbekend dossier: ' || coalesce(p->>'slug', '')); end if;
  update dossiers set
    stand = coalesce(left(p->>'stand', 1500), stand),
    betekenis = coalesce(left(p->>'betekenis', 1000), betekenis),
    open_vragen = case when p ? 'open_vragen' then (select coalesce(array_agg(left(v, 240)), '{}') from (select jsonb_array_elements_text(p->'open_vragen') v limit 6) x) else open_vragen end,
    spelers = case when p ? 'spelers' then (select coalesce(array_agg(left(v, 60)), '{}') from (select jsonb_array_elements_text(p->'spelers') v limit 14) x) else spelers end,
    status = case when p->>'status' in ('loopt', 'besloten', 'rustig', 'gesloten') then p->>'status' else status end,
    stand_bijgewerkt = case when p ? 'stand' then now() else stand_bijgewerkt end,
    stand_door = case when p ? 'stand' then left(coalesce(p->>'door', 'run'), 80) else stand_door end
  where id = d.id;
  for m in select * from jsonb_array_elements(coalesce(p->'momenten', '[]')) loop
    begin
      insert into dossier_momenten (dossier_id, datum, datum_label, titel, soort, zeker, item_id, bron_url)
      values (d.id, (m->>'datum')::date, left(m->>'label', 40), left(m->>'titel', 160),
              case when m->>'soort' in ('besluit','ingang','deadline','stemming','publicatie','bijeenkomst','aankondiging','horizon') then m->>'soort' else 'aankondiging' end,
              coalesce((m->>'zeker')::boolean, true),
              (select id from items where id = (m->>'item_id')::bigint),
              case when m->>'bron_url' ~ '^https?://' then left(m->>'bron_url', 500) end)
      on conflict (dossier_id, datum, titel) do nothing;
      n_m := n_m + 1;
    exception when others then null;
    end;
  end loop;
  for k in select jsonb_array_elements_text(coalesce(p->'koppel', '[]')) loop
    insert into dossier_items (dossier_id, item_id, bron, rol)
    select d.id, i.id, 'run', public.dossier_rol(i.kop, i.zin) from items i where i.id = k::bigint
    on conflict (dossier_id, item_id) do update set uitgesloten = false, bron = 'run';
    n_k := n_k + 1;
  end loop;
  for k in select jsonb_array_elements_text(coalesce(p->'ontkoppel', '[]')) loop
    update dossier_items set uitgesloten = true where dossier_id = d.id and item_id = k::bigint;
    n_o := n_o + 1;
  end loop;
  for k in select jsonb_object_keys(coalesce(p->'rollen', '{}')) loop
    update dossier_items set rol = p->'rollen'->>k
     where dossier_id = d.id and item_id = k::bigint and p->'rollen'->>k in ('besluit','standpunt','cijfers','aankondiging','ontwikkeling');
  end loop;
  return jsonb_build_object('slug', d.slug, 'momenten', n_m, 'gekoppeld', n_k, 'ontkoppeld', n_o);
end $f$;

-- Werklijst voor het weekoverzicht: per dossier de stand en de berichten die na de stand binnenkwamen
create or replace function public.dossier_werk()
 returns jsonb language sql stable set search_path to 'public'
as $f$
  select coalesce(jsonb_agg(jsonb_build_object('slug', d.slug, 'titel', d.titel, 'stand', d.stand, 'open_vragen', d.open_vragen,
      'stand_bijgewerkt', d.stand_bijgewerkt,
      'nieuw', (select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'datum', i.nieuws_datum, 'kop', i.kop, 'zin', i.zin, 'rol', x.rol) order by i.nieuws_datum), '[]'::jsonb)
                  from dossier_items x join items i on i.id = x.item_id
                 where x.dossier_id = d.id and not x.uitgesloten and (d.stand_bijgewerkt is null or x.created_at > d.stand_bijgewerkt)),
      'komend', (select coalesce(jsonb_agg(jsonb_build_object('datum', m.datum, 'titel', m.titel) order by m.datum), '[]'::jsonb)
                   from dossier_momenten m where m.dossier_id = d.id and m.datum >= current_date)
    ) order by d.volgorde), '[]'::jsonb)
  from dossiers d where d.actief
$f$;

-- Rechten: lezen voor ingelogde gebruikers, schrijven alleen voor de runs (zie ook rechten.sql)
revoke execute on function public.dossier_koppel(bigint) from public, anon, authenticated;
revoke execute on function public.dossier_regel_toepassen(text) from public, anon, authenticated;
revoke execute on function public.dossier_bijwerken(jsonb) from public, anon, authenticated;
revoke execute on function public.dossier_werk() from public, anon, authenticated;
revoke execute on function public.items_dossiers() from public, anon, authenticated;
revoke execute on function public.dossiers_lijst() from public, anon;
revoke execute on function public.dossier_detail(text) from public, anon;
revoke execute on function public.dossier_rol(text, text) from public, anon;
grant execute on function public.dossiers_lijst() to authenticated;
grant execute on function public.dossier_detail(text) to authenticated;
grant execute on function public.dossier_rol(text, text) to authenticated;
