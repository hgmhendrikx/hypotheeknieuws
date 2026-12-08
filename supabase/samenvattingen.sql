-- Lange samenvattingen per artikel (sinds 8-12-2026)
--
-- Eén samenvatting per artikel, niet per bericht: de sleutel is norm_url(bron_url), dezelfde
-- normalisatie die de ontdubbeling gebruikt. Een artikel dat in de dag-, de week- en de top-lijst
-- staat, heeft zo één samenvatting.
--
-- Schrijven: alleen de runs (dagrun, feedrun) via samenvattingen_opslaan(jsonb).
-- Werkvoorraad voor de runs: samenvatting_werk(datum, max) geeft artikelen zonder samenvatting,
-- met de artikeltekst uit pagina_cache (die de database elk uur ophaalt en 30 dagen bewaart).
-- Lezen: de site via samenvattingen(urls) en zoek_items (zoekt nu ook in de samenvatting).
--
-- De inhoud staat alleen in de database, niet in deze openbare repo.

set local hm.onderhoud = 'aan';

create table if not exists public.artikel_samenvatting (
  url_norm     text primary key,
  url          text not null,
  tekst        text not null,                      -- 2 tot 4 alinea's, ongeveer 200 woorden, eigen woorden
  feiten       jsonb not null default '[]'::jsonb, -- ["bedrag, percentage, aantal of datum met context", ...]
  partijen     jsonb not null default '[]'::jsonb, -- [{"naam": "...", "standpunt": "..."}]
  vervolg      jsonb not null default '[]'::jsonb, -- [{"datum": "JJJJ-MM-DD" of null, "tekst": "..."}]
  basis        text not null check (basis in ('artikel', 'intro')), -- hele artikel, of alleen titel en intro
  woorden      int not null,
  door         text not null check (door in ('dagrun', 'feedrun', 'weekrun', 'inhaal')),
  gemaakt_at   timestamptz not null default now(),
  bijgewerkt_at timestamptz not null default now()
);

alter table public.artikel_samenvatting enable row level security;
drop policy if exists artikel_samenvatting_lezen on public.artikel_samenvatting;
create policy artikel_samenvatting_lezen on public.artikel_samenvatting for select to authenticated using (true);
revoke all on public.artikel_samenvatting from anon;
grant select on public.artikel_samenvatting to authenticated;

-- Werkvoorraad: artikelen uit de berichten zonder samenvatting, nieuwste eerst.
-- p_datum: alleen artikelen uit de dageditie van die datum (null = alle, nieuwste eerst).
-- Per artikel: url, bron, kop, zin, impact, nieuwsdatum, en uit pagina_cache uitkomst, titel,
-- beschrijving en tekst (ingekort tot p_tekens). uitkomst null = nog niet opgehaald: lees de pagina
-- dan met pagina_lezen / paginas_lezen. Valt er geen tekst te lezen, dan schrijft de run een
-- samenvatting met basis 'intro' op titel, beschrijving (ook uit de feed) en de bestaande zin.
create or replace function public.samenvatting_werk(p_datum date default null, p_max int default 15, p_tekens int default 9000)
returns jsonb
language sql stable
set search_path = public
as $$
  with b as (
    select distinct on (public.norm_url(i.bron_url))
      public.norm_url(i.bron_url) as un, i.bron_url, i.bron_naam, i.kop, i.zin, i.impact, i.nieuws_datum, e.datum as ed_datum
    from items i join editions e on e.id = i.edition_id
    where i.bron_url ~ '^https?://'
      and (p_datum is null or (e.soort = 'dag' and e.datum = p_datum))
      and not exists (select 1 from artikel_samenvatting s where s.url_norm = public.norm_url(i.bron_url))
    order by public.norm_url(i.bron_url), (i.kop is not null) desc, i.nieuws_datum desc
  )
  select coalesce(jsonb_agg(x order by x->>'nieuws_datum' desc), '[]'::jsonb)
  from (
    select jsonb_build_object(
      'url', b.bron_url, 'bron', b.bron_naam, 'kop', b.kop, 'zin', b.zin, 'impact', b.impact,
      'nieuws_datum', b.nieuws_datum,
      'uitkomst', c.uitkomst, 'titel', coalesce(c.titel, f.titel),
      'beschrijving', coalesce(nullif(c.beschrijving, ''), f.beschrijving),
      'tekst', case when c.uitkomst = 'ok' then left(c.tekst, greatest(coalesce(p_tekens, 9000), 1000)) end,
      'tekens', case when c.uitkomst = 'ok' then length(c.tekst) end) as x
    from b
    left join pagina_cache c on c.url_norm = b.un
    left join lateral (select fr.titel, fr.beschrijving from feed_ruw fr where fr.link_norm = b.un order by fr.opgehaald_at desc limit 1) f on true
    order by b.nieuws_datum desc
    limit least(greatest(coalesce(p_max, 15), 1), 40)
  ) q;
$$;

-- Opslaan door de runs.
-- p = {"door": "dagrun|feedrun|weekrun|inhaal", "overschrijf": false,
--      "samenvattingen": [{"url": "...", "tekst": "...", "feiten": ["..."], "partijen": [{"naam": "...", "standpunt": "..."}],
--                          "vervolg": [{"datum": "JJJJ-MM-DD" of null, "tekst": "..."}], "basis": "artikel|intro"}]}
-- Controles: de url moet bij een bericht horen; basis artikel 50-320 woorden (kort artikel = korte samenvatting), intro 25-200;
-- hooguit 8 feiten, 6 partijen en 5 vervolgstappen; een bestaande samenvatting blijft staan tenzij overschrijf.
-- Een geweigerde samenvatting raakt het bericht niet. Uitkomst: opgeslagen, bestond_al, geweigerd [{url, reden}].
create or replace function public.samenvattingen_opslaan(p jsonb)
returns jsonb
language plpgsql
set search_path = public
as $$
declare
  s jsonb; u text; un text; t text; w int; b text; d text := coalesce(p->>'door', 'inhaal');
  ok int := 0; al int := 0; fout jsonb := '[]'::jsonb; reden text;
  ov boolean := coalesce((p->>'overschrijf')::boolean, false);
  v jsonb;
begin
  if d not in ('dagrun', 'feedrun', 'weekrun', 'inhaal') then raise exception 'door onbekend: %', d; end if;
  for s in select * from jsonb_array_elements(coalesce(p->'samenvattingen', '[]'::jsonb)) loop
    u := nullif(btrim(s->>'url'), ''); un := public.norm_url(u);
    t := btrim(regexp_replace(coalesce(s->>'tekst', ''), '[ \t]+', ' ', 'g'));
    b := s->>'basis';
    w := coalesce(array_length(regexp_split_to_array(t, '\s+'), 1), 0);
    reden := case
      when un is null then 'geen url'
      when not exists (select 1 from items i where public.norm_url(i.bron_url) = un) then 'url hoort bij geen bericht'
      when b is null or b not in ('artikel', 'intro') then 'basis moet artikel of intro zijn'
      when b = 'artikel' and (w < 50 or w > 320) then format('lengte %s woorden (artikel: 50-320)', w)
      when b = 'intro' and (w < 25 or w > 200) then format('lengte %s woorden (intro: 25-200)', w)
      when jsonb_typeof(coalesce(s->'feiten', '[]')) <> 'array' or jsonb_array_length(coalesce(s->'feiten', '[]')) > 8 then 'feiten: lijst van hooguit 8'
      when jsonb_typeof(coalesce(s->'partijen', '[]')) <> 'array' or jsonb_array_length(coalesce(s->'partijen', '[]')) > 6 then 'partijen: lijst van hooguit 6'
      when jsonb_typeof(coalesce(s->'vervolg', '[]')) <> 'array' or jsonb_array_length(coalesce(s->'vervolg', '[]')) > 5 then 'vervolg: lijst van hooguit 5'
    end;
    if reden is null then
      -- vervolgdatums moeten echte datums zijn (of null)
      for v in select * from jsonb_array_elements(coalesce(s->'vervolg', '[]')) loop
        if v->>'datum' is not null and (v->>'datum') !~ '^\d{4}-\d{2}-\d{2}$' then reden := 'vervolg: datum als JJJJ-MM-DD of null'; end if;
      end loop;
    end if;
    if reden is not null then
      fout := fout || jsonb_build_object('url', u, 'reden', reden);
      continue;
    end if;
    if exists (select 1 from artikel_samenvatting a where a.url_norm = un) and not ov then al := al + 1; continue; end if;
    insert into artikel_samenvatting (url_norm, url, tekst, feiten, partijen, vervolg, basis, woorden, door)
    values (un, u, t, coalesce(s->'feiten', '[]'), coalesce(s->'partijen', '[]'), coalesce(s->'vervolg', '[]'), b, w, d)
    on conflict (url_norm) do update set url = excluded.url, tekst = excluded.tekst, feiten = excluded.feiten,
      partijen = excluded.partijen, vervolg = excluded.vervolg, basis = excluded.basis, woorden = excluded.woorden,
      door = excluded.door, bijgewerkt_at = now();
    ok := ok + 1;
  end loop;
  return jsonb_build_object('opgeslagen', ok, 'bestond_al', al, 'geweigerd', fout);
end $$;

-- Voor de site: samenvattingen bij een lijst links (zoals ze in items.bron_url staan).
create or replace function public.samenvattingen(p_urls text[])
returns table(url text, tekst text, feiten jsonb, partijen jsonb, vervolg jsonb, basis text, woorden int, gemaakt_at timestamptz)
language sql stable
set search_path = public
as $$
  select x.u, s.tekst, s.feiten, s.partijen, s.vervolg, s.basis, s.woorden, s.gemaakt_at
  from unnest(coalesce(p_urls, '{}')) as x(u)
  join artikel_samenvatting s on s.url_norm = public.norm_url(x.u)
  limit 400;
$$;

-- Zoeken: nu ook in de lange samenvatting (tekst, feiten en partijen)
create or replace function public.zoek_items(p_q text, p_n integer default 60)
returns table(id bigint, sectie text, categorie text, kop text, zin text, waarom text, impact text, labels text[], bron_naam text, bron_url text, nieuws_datum date, datum date, soort text, rang real)
language sql stable
set search_path = public
as $$
  with q as (select websearch_to_tsquery('dutch', left(coalesce(p_q, ''), 200)) as q, '%' || left(btrim(coalesce(p_q, '')), 100) || '%' as l),
  doc as (
    select i.*, e.datum as ed_datum, e.soort as ed_soort,
      coalesce(i.kop, '') || ' ' || i.zin || ' ' || coalesce(i.categorie, '') || ' ' || coalesce(i.waarom, '') || ' ' || coalesce(i.impact, '') as kort,
      coalesce(s.tekst, '') || ' ' || coalesce(s.feiten::text, '') || ' ' || coalesce(s.partijen::text, '') as lang
    from items i join editions e on e.id = i.edition_id
    left join artikel_samenvatting s on s.url_norm = public.norm_url(i.bron_url)
  ),
  hit as (
    select d.*,
      -- treffers in kop/zin wegen zwaarder dan treffers alleen in de samenvatting
      ts_rank(to_tsvector('dutch'::regconfig, d.kort), q.q) * 2 + ts_rank(to_tsvector('dutch'::regconfig, d.lang), q.q) * 0.5 as rk
    from doc d, q
    where length(btrim(coalesce(p_q, ''))) >= 2 and (
      to_tsvector('dutch'::regconfig, d.kort) @@ q.q
      or to_tsvector('dutch'::regconfig, d.lang) @@ q.q
      or d.zin ilike q.l or d.kop ilike q.l)
  ),
  uniek as (
    select distinct on (md5(h.zin)) h.* from hit h order by md5(h.zin), (h.ed_soort = 'dag') desc, h.ed_datum desc
  )
  select u.id, u.sectie, u.categorie, u.kop, u.zin, u.waarom, u.impact, u.labels, u.bron_naam, u.bron_url, u.nieuws_datum,
         u.ed_datum, u.ed_soort, u.rk::real
  from uniek u order by u.ed_datum desc, u.rk desc limit least(greatest(coalesce(p_n, 60), 1), 200)
$$;

-- Rechten: lezen voor ingelogde gebruikers, schrijven en werkvoorraad alleen voor de runs (zie ook rechten.sql)
revoke execute on function public.samenvatting_werk(date, int, int), public.samenvattingen_opslaan(jsonb) from public, anon, authenticated;
revoke execute on function public.samenvattingen(text[]), public.zoek_items(text, integer) from public, anon;
grant execute on function public.samenvattingen(text[]), public.zoek_items(text, integer) to authenticated;
