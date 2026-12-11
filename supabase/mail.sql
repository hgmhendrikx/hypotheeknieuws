-- Nieuwsbrief-export van het weekoverzicht (e-mail met volledige HTML in de body).
-- Gebruik: select public.week_mail('2026-11-06');
-- Resultaat: {"onderwerp":"...","html":"<!doctype html>...","tekst":"...","items":N,"kb":N}
--
-- Opmaak sinds 11-12-2026 (zelfde indeling als de weekpagina op de site):
--   kop over de hele breedte
--   links  : inhoud met ankerlinks naar de secties; elk blok heeft een link terug naar de inhoud
--   midden : weekduiding, top 5, watchlist, bedrijven, LinkedIn, nieuws, toezicht & beleid, vooruitblik
--            ("Meer context" staat sinds 11-12 op verzoek NIET in de mail: in Outlook klapt <details> niet in
--            en de mail werd 126 KB. mail_ctx() blijft bestaan voor als het terug moet.)
--   rechts : rentepaneel zoals op de site (week in één regel, kerncijfers, positie, top 5, rentecurve)
--   onder  : Wie beweegt eerst, NHG 10 jaar, laatste 14 dagen (tarief_golven), met het vooruitzicht
--
-- Alle opmaak staat INLINE (style-attributen), de kolommen zijn een gewone tabel. Reden: bij de eerste
-- testmail (11-12) kwam de mail zonder opmaak aan. Het <style>-blok en de class-attributen gingen
-- onderweg verloren (verzonden 79,6 KB tegen 84 KB HTML); de oude mail met inline stijlen kwam wel goed aan.
-- De generator schrijft daarom eerst korte klassen en mail_inline() zet die om naar style-attributen
-- volgens mail_stijl(). Geen <style>, geen media queries, geen voorwaardelijk commentaar voor Outlook.
-- Gevolg: op een telefoon staan de kolommen naast elkaar (inzoomen of opzij schuiven).
-- Alleen uitvoerbaar met de service-/postgres-rol (geen toegang voor anon/authenticated).

set local hm.onderhoud = 'aan';

drop function if exists public.mail_row(text, text, text, text, text);
drop function if exists public.mail_block(text, int, text);

create or replace function public.mail_esc(t text) returns text
 language sql immutable set search_path to 'public' as $fn$
  select replace(replace(replace(replace(replace(coalesce(t,''),'&','&amp;'),'<','&lt;'),'>','&gt;'),'"','&quot;'),'''','&#39;') $fn$;

create or replace function public.mail_pc(x numeric) returns text
 language sql immutable set search_path to 'public' as $fn$
  select case when x is null then 'n.b.' else replace(round(x,2)::text,'.',',') end $fn$;

create or replace function public.mail_dm(d date) returns text
 language sql immutable set search_path to 'public' as $fn$
  select case when d is null then 'n.b.' else extract(day from d)::int || '/' || extract(month from d)::int end $fn$;

-- getal met teken: +5, −5, ±0
create or replace function public.mail_tk(n numeric) returns text
 language sql immutable set search_path to 'public' as $fn$
  select case when n is null then '' when n > 0 then '+' when n < 0 then '−' else '±' end || coalesce(abs(round(n))::text, '') $fn$;

create or replace function public.mail_dl(n int) returns text
 language sql immutable set search_path to 'public' as $fn$
  select case when n is null then 'vorige week n.b.'
              when n = 0 then '▬ gelijk t.o.v. vorige week'
              else case when n > 0 then '▲ ' else '▼ ' end || abs(n) || ' bp ' || case when n > 0 then 'hoger' else 'lager' end || ' t.o.v. vorige week' end $fn$;

-- ---------- stijlen: klasse -> inline CSS. Eén klasse per regel; bij meer klassen telt de laatste.
create or replace function public.mail_stijl() returns jsonb
 language sql immutable set search_path to 'public' as $fn$
  select jsonb_build_object(
    'bgt', 'background:#EEF2F7',
    'ot', 'padding:16px 8px',
    'wrap', 'max-width:1020px;margin:0 auto;background:#ffffff;border-radius:16px;text-align:left',
    'cn', 'vertical-align:top;width:150px;padding:0 14px 0 14px',
    'cm', 'vertical-align:top',
    'cr', 'vertical-align:top;width:282px;padding:0 14px 18px 14px',
    'onder', 'font-family:Arial,sans-serif;padding:0 14px 22px;font-size:14px;line-height:21px;color:#0F172A',
    'hd', 'font-family:Arial,sans-serif;padding:22px 24px 14px',
    'hr', 'font-size:13px;line-height:19px;color:#64748B',
    'kk', 'font-weight:bold;font-size:12px;letter-spacing:1px;text-transform:uppercase;color:#4F46E5',
    'tt1', 'font-weight:bold;font-size:30px;line-height:38px;color:#0F172A',
    'nvp', 'font-family:Arial,sans-serif;padding:4px 0 14px 0',
    'nh', 'font-weight:bold;font-size:11px;letter-spacing:1px;text-transform:uppercase;color:#64748B;padding:4px 8px 6px',
    'nl', 'display:block;padding:5px 8px;margin:0 0 2px;border-radius:6px;color:#312E81;text-decoration:none;font-size:13px;line-height:18px;background:#F5F7FB',
    'nr2', 'background:#EEF2FF',
    'nc', 'color:#64748B;font-size:11px',
    'blk', 'border:1px solid #CBD5E1;border-radius:12px;border-collapse:separate;margin:0 0 18px',
    'bh', 'font-family:Arial,sans-serif;background:#EEF2FF;border-left:4px solid #4F46E5;padding:10px 14px;font-weight:bold;font-size:13px;letter-spacing:1px;text-transform:uppercase;color:#312E81',
    'tu', 'float:right;font-weight:normal;font-size:11px;letter-spacing:0;text-transform:none;text-decoration:none;color:#4F46E5',
    'bdg', 'background:#4F46E5;color:#ffffff;padding:1px 7px;border-radius:9px;font-size:11px;letter-spacing:0',
    'it', 'font-family:Arial,sans-serif;padding:10px 14px;border-top:1px solid #E2E8F0;font-size:14px;line-height:21px;color:#0F172A',
    'h', 'font-size:15px;line-height:21px;font-weight:bold;padding-bottom:2px',
    'nr', 'background:#4F46E5;color:#ffffff;padding:0 6px;border-radius:10px;font-size:12px',
    'sub', 'font-size:13px;line-height:19px;color:#475569;padding-top:2px',
    'm', 'font-size:12px;line-height:18px;color:#64748B;padding-top:4px',
    'mt12', 'padding-top:12px',
    'm2', 'color:#64748B;font-size:11px',
    'fn', 'font-weight:normal;color:#64748B',
    'sg', 'font-family:Arial,sans-serif;background:#F8FAFC;border-top:1px solid #E2E8F0;padding:6px 14px;font-weight:bold;font-size:11px;letter-spacing:.5px;text-transform:uppercase;color:#64748B',
    'p', 'padding:1px 6px;border-radius:9px;font-size:11px;font-weight:bold',
    'hy', 'background:#E0E7FF;color:#3730A3',
    'di', 'background:#E0F2FE;color:#075985',
    'bo', 'background:#FEF3C7;color:#92400E',
    'px', 'background:#E2E8F0;color:#334155',
    'dn', 'color:#16A34A;font-weight:bold',
    'up', 'color:#DC2626;font-weight:bold',
    'fl', 'color:#64748B',
    'e', 'color:#15803D;font-weight:bold',
    'v', 'color:#4F46E5;font-weight:bold'
  ) || jsonb_build_object(  -- in twee delen: jsonb_build_object accepteert hooguit 100 argumenten
    'cx', 'margin-top:6px;border-top:1px dashed #CBD5E1;padding-top:4px',
    'cs', 'cursor:pointer;color:#4F46E5;font-size:13px;font-weight:bold',
    'csn', 'font-weight:normal;color:#64748B;font-size:12px',
    'cxb', 'font-size:13px;line-height:19px;color:#334155;padding:4px 0 2px',
    'cp', 'margin:0 0 8px',
    'cu', 'margin:0 0 8px;padding-left:18px',
    'ck', 'font-weight:bold;font-size:11px;text-transform:uppercase;color:#64748B',
    'cv', 'font-size:11px;color:#64748B;font-style:italic',
    'rsp', 'font-family:Arial,sans-serif;background:#F5F7FB;border:1px solid #E2E8F0;border-radius:12px;padding:4px 14px 14px;font-size:13px;line-height:18px;color:#0F172A',
    'sh', 'font-weight:bold;font-size:11px;letter-spacing:1px;text-transform:uppercase;color:#64748B;padding:14px 0 6px',
    'sh2', 'font-weight:bold;font-size:11px;letter-spacing:1px;text-transform:uppercase;color:#312E81',
    'du', 'font-size:12px;line-height:17px;background:#ffffff;border:1px solid #E2E8F0;border-left:3px solid #64748B;border-radius:8px;padding:6px 9px;margin:0 0 8px',
    'dneg', 'border-left:3px solid #D97706',
    'dpos', 'border-left:3px solid #16A34A',
    'rl', 'font-size:12px;line-height:17px;background:#ffffff;border:1px solid #E2E8F0;border-radius:8px;padding:6px 9px;margin:0 0 8px',
    'kpi', 'background:#ffffff;border:1px solid #E2E8F0;border-radius:10px;border-collapse:separate;margin:0 0 8px',
    'kc', 'font-family:Arial,sans-serif;padding:8px 12px',
    'kt', 'font-size:12px;color:#64748B',
    'kv', 'font-size:24px;line-height:30px;font-weight:bold;color:#0F172A;white-space:nowrap',
    'kd', 'font-size:12px;line-height:16px;color:#64748B',
    'wa', 'color:#D97706',
    'ptab', 'background:#ffffff;border:1px solid #E2E8F0;border-radius:10px;border-collapse:separate',
    'ph', 'font-family:Arial,sans-serif;font-size:10px;line-height:12px;color:#64748B;font-weight:normal;padding:5px 2px;text-align:center',
    'pn', 'font-family:Arial,sans-serif;text-align:left;font-size:12px;font-weight:bold;padding:4px 2px 4px 8px;white-space:nowrap',
    'pc', 'font-family:Arial,sans-serif;text-align:center;font-size:13px;line-height:14px;padding:4px 2px;color:#0F172A',
    'i5', 'color:#15803D',
    'h4', 'font-weight:bold;font-size:12px;padding:8px 0 2px;color:#0F172A',
    'tc', 'font-family:Arial,sans-serif;font-size:13px;padding:2px 0;color:#0F172A',
    'tn', 'font-size:11px;color:#64748B;width:16px',
    'tr', 'text-align:right;font-weight:bold;white-space:nowrap',
    'sp', 'border-top:1px solid #E2E8F0;font-size:11px;color:#64748B',
    'gl', 'padding:0 4px;border-radius:3px;font-weight:bold;font-size:11px',
    'd2', 'background:#86EFAC;color:#14532D',
    'u2', 'background:#FCA5A5;color:#7F1D1D',
    'nw', 'background:#FEF3C7;color:#92400E',
    'oz', 'border:1px dashed #64748B',
    'ft', 'font-family:Arial,sans-serif;border-top:1px solid #E2E8F0;padding:12px 0 0;font-size:12px;line-height:18px;color:#64748B'
  ) $fn$;

-- class="a b" -> style="…" volgens mail_stijl(); onbekende klassen vallen weg.
-- Een element heeft nooit zowel class als style (de generator gebruikt dan een klasse).
create or replace function public.mail_inline(p_html text) returns text
 language plpgsql stable set search_path to 'public' as $fn$
declare s jsonb := public.mail_stijl(); h text := p_html; v text; st text;
begin
  for v in select distinct m[1] from regexp_matches(p_html, ' class="([^"]*)"', 'g') as m loop
    select string_agg(s ->> t, ';' order by o) into st
      from regexp_split_to_table(v, ' ') with ordinality as x(t, o) where s ? t;
    h := replace(h, ' class="' || v || '"', case when coalesce(st, '') <> '' then ' style="' || st || '"' else '' end);
  end loop;
  return h;
end $fn$;

create or replace function public.mail_pills(l jsonb) returns text
 language sql immutable set search_path to 'public' as $fn$
  select coalesce(string_agg('<span class="p ' || case v when 'Hypo' then 'hy' when 'Digi' then 'di' when 'Board' then 'bo' else 'px' end || '">'
    || public.mail_esc(v) || '</span>', ' ' order by o), '')
  from jsonb_array_elements_text(case when jsonb_typeof(l) = 'array' then l else '[]'::jsonb end) with ordinality as t(v, o) $fn$;

create or replace function public.mail_src(naam text, url text) returns text
 language sql immutable set search_path to 'public' as $fn$
  select case when coalesce(url,'') ~* '^https?://'
    then '<a href="' || public.mail_esc(url) || '" style="color:#4F46E5">' || public.mail_esc(coalesce(nullif(naam,''),'bron')) || '</a>'
    else '' end $fn$;

create or replace function public.mail_meta(parts text[]) returns text
 language sql immutable set search_path to 'public' as $fn$
  select case when x = '' then '' else '<div class="m">' || x || '</div>' end
  from (select coalesce(string_agg(p, ' · ' order by o) filter (where coalesce(p,'') <> ''), '') as x
        from unnest(parts) with ordinality as t(p, o)) s $fn$;

create or replace function public.mail_arrow(r text, per text) returns text
 language sql immutable set search_path to 'public' as $fn$
  select case when r in ('down','up','flat','mix','?') then
    ' <span class="' || case r when 'down' then 'dn' when 'up' then 'up' else 'fl' end || '">'
    || case r when 'down' then '▼ gedaald' when 'up' then '▲ gestegen' when 'flat' then '▬ gelijk' when 'mix' then '▼▲ wisselend' else '? onzeker' end
    || case when coalesce(per,'') <> '' then ' per ' || public.mail_esc(per) else '' end || '</span>'
    else '' end $fn$;

-- naam in de kleur van het eigen label (groen) of een gevolgd label (blauw)
create or replace function public.mail_naam(n text) returns text
 language sql stable set search_path to 'public' as $fn$
  select case (select soort from eigen_labels where naam = n) when 'eigen' then '<span class="e">' || public.mail_esc(n) || '</span>'
    when 'volgen' then '<span class="v">' || public.mail_esc(n) || '</span>' else public.mail_esc(n) end $fn$;

-- "Meer context": de lange samenvatting van het artikel (artikel_samenvatting), inklapbaar
create or replace function public.mail_ctx(p_url text) returns text
 language sql stable set search_path to 'public' as $fn$
  select coalesce((
    select '<details class="cx"><summary class="cs">Meer context <span class="csn">· ' || s.woorden || ' woorden'
      || case when s.basis = 'intro' then ' · alleen intro' else '' end || '</span></summary><div class="cxb">'
      || coalesce((select string_agg('<p class="cp">' || public.mail_esc(btrim(a)) || '</p>', '' order by o)
                   from regexp_split_to_table(s.tekst, E'\\n\\s*\\n') with ordinality as t(a, o) where btrim(a) <> ''), '')
      || coalesce((select '<div class="ck">Feiten en cijfers</div><ul class="cu">' || string_agg('<li>' || public.mail_esc(f) || '</li>', '' order by o) || '</ul>'
                   from jsonb_array_elements_text(case when jsonb_typeof(s.feiten) = 'array' then s.feiten else '[]' end) with ordinality as t(f, o)
                   where btrim(f) <> '' having count(*) > 0), '')
      || coalesce((select '<div class="ck">Wie zegt wat</div><ul class="cu">' || string_agg('<li><b>' || public.mail_esc(x ->> 'naam') || '</b>'
                     || case when coalesce(x ->> 'standpunt','') <> '' then ': ' || public.mail_esc(x ->> 'standpunt') else '' end || '</li>', '' order by o) || '</ul>'
                   from jsonb_array_elements(case when jsonb_typeof(s.partijen) = 'array' then s.partijen else '[]' end) with ordinality as t(x, o)
                   where coalesce(x ->> 'naam','') <> '' having count(*) > 0), '')
      || coalesce((select '<div class="ck">Wat volgt</div><ul class="cu">' || string_agg('<li>'
                     || case when coalesce(x ->> 'datum','') ~ '^\d{4}-\d{2}-\d{2}$' then '<b>' || public.mail_dm((x ->> 'datum')::date) || '</b> ' else '' end
                     || public.mail_esc(x ->> 'tekst') || '</li>', '' order by o) || '</ul>'
                   from jsonb_array_elements(case when jsonb_typeof(s.vervolg) = 'array' then s.vervolg else '[]' end) with ordinality as t(x, o)
                   where coalesce(x ->> 'tekst','') <> '' having count(*) > 0), '')
      || '<div class="cv">Samenvatting in eigen woorden op basis van '
      || case when s.basis = 'intro' then 'alleen de titel en het intro (het artikel zelf was niet te lezen)' else 'het hele artikel' end
      || '. Lees voor citaten en details het origineel bij de bron.</div></div></details>'
    from artikel_samenvatting s where p_url is not null and s.url_norm = public.norm_url(p_url)), '') $fn$;

-- head, lead, sub, meta en ctx zijn al HTML; tekst wordt hier geëscaped.
create or replace function public.mail_row(head text, lead text, tekst text, sub text, meta text, ctx text default '') returns text
 language sql immutable set search_path to 'public' as $fn$
  select '<tr><td class="it">'
    || case when coalesce(head,'') <> '' then '<div class="h">' || head || '</div>' else '' end
    || case when coalesce(lead,'') <> '' then '<b>' || lead || '</b> ' else '' end
    || public.mail_esc(tekst)
    || case when coalesce(sub,'') <> '' then '<div class="sub">' || sub || '</div>' else '' end
    || coalesce(meta,'') || coalesce(ctx,'') || '</td></tr>' $fn$;

create or replace function public.mail_sg(t text) returns text
 language sql immutable set search_path to 'public' as $fn$
  select '<tr><td class="sg">' || public.mail_esc(t) || '</td></tr>' $fn$;

-- blok met anker (id) en een link terug naar de inhoud
create or replace function public.mail_block(id text, title text, n int, rows text) returns text
 language sql immutable set search_path to 'public' as $fn$
  select case when coalesce(rows,'') = '' then '' else
    '<a name="' || id || '" id="' || id || '"></a><table role="presentation" width="100%" cellpadding="0" cellspacing="0" class="blk"><tr><td class="bh">'
    || '<a class="tu" href="#inhoud">↑ inhoud</a>' || title || case when n is not null then ' <span class="bdg">' || n || '</span>' else '' end
    || '</td></tr>' || rows || '</table>' end $fn$;

-- ---------- Wie beweegt eerst: tariefstappen per aanbieder per dag (zelfde data en volgorde als de site)
-- De tabel gebruikt bgcolor- en align-attributen (kort, en Outlook toont ze altijd).
create or replace function public.mail_golf(p_datum date, p_dagen int default 14, p_pagina text default 'nhg_10') returns text
 language plpgsql stable set search_path to 'public' as $fn$
declare
  g jsonb; kop text; swr text; body text := ''; r record; d record; cel text; rest text; swt int;
  dagk text[] := array['ma','di','wo','do','vr','za','zo'];
  bp int; ander text; onz boolean; prod boolean; tip text; nv int; bg text; fg text; niv int;
  th text := '<th width="30" style="font-family:Arial,sans-serif;font-size:11px;line-height:13px;padding:2px 3px;white-space:nowrap;vertical-align:bottom;';
begin
  g := public.tarief_golven(p_datum, p_dagen, p_pagina);
  if g is null or jsonb_array_length(coalesce(g -> 'rijen', '[]')) = 0 or jsonb_array_length(coalesce(g -> 'dagen', '[]')) = 0 then return ''; end if;

  select string_agg(th || case when (v ->> 'omlaag')::int + (v ->> 'omhoog')::int >= 4 then 'color:#0F172A;font-weight:bold' else 'color:#64748B;font-weight:normal' end
      || '" title="' || (v ->> 'omlaag') || ' omlaag, ' || (v ->> 'omhoog') || ' omhoog · ' || (v ->> 'metingen') || ' metingen">'
      || dagk[extract(isodow from (v ->> 'dag')::date)::int] || '<br>' || public.mail_dm((v ->> 'dag')::date)
      || case when (v ->> 'omlaag')::int + (v ->> 'omhoog')::int >= 4 then '<br>'
           || case when (v ->> 'omlaag')::int > 0 then '<span style="color:#16A34A">' || (v ->> 'omlaag') || '▼</span>' else '' end
           || case when (v ->> 'omhoog')::int > 0 then '<span style="color:#DC2626">' || (v ->> 'omhoog') || '▲</span>' else '' end else '' end
      || '</th>', '' order by o)
    into kop from jsonb_array_elements(g -> 'dagen') with ordinality as t(v, o);

  select string_agg(case when s is not null and s ->> 'stap' is not null
      then '<td style="color:' || case when (s ->> 'stap')::numeric < 0 then '#16A34A' when (s ->> 'stap')::numeric > 0 then '#DC2626' else '#64748B' end
        || '" title="Swap 10j slot ' || public.mail_dm((v ->> 'dag')::date) || ': ' || public.mail_pc((s ->> 'swap')::numeric) || '%">' || public.mail_tk((s ->> 'stap')::numeric) || '</td>'
      else '<td></td>' end, '' order by o)
    into swr
    from jsonb_array_elements(g -> 'dagen') with ordinality as t(v, o)
    left join lateral (select x as s from jsonb_array_elements(g -> 'swap') x where x ->> 'datum' = v ->> 'dag' limit 1) q on true;
  select sum((x ->> 'stap')::numeric)::int into swt from jsonb_array_elements(g -> 'swap') x
   where x ->> 'stap' is not null and x ->> 'datum' >= (g -> 'dagen' -> 0 ->> 'dag') and x ->> 'datum' <= (g -> 'dagen' -> -1 ->> 'dag');

  for r in select v as x from jsonb_array_elements(g -> 'rijen') with ordinality as t(v, o)
            where jsonb_array_length(v -> 'stappen') > 0 or coalesce(v ->> 'label','') <> '' order by o loop
    cel := '';
    for d in select v ->> 'dag' as dag from jsonb_array_elements(g -> 'dagen') with ordinality as t(v, o) order by o loop
      select sum(coalesce((s ->> 'bp')::int, 0))::int, min(case when s ->> 'soort' <> 'wijziging' then s ->> 'soort' end),
             bool_or(coalesce((s ->> 'onzeker')::boolean, false)), bool_or(coalesce((s ->> 'product')::boolean, false)), count(*)::int,
             string_agg(case s ->> 'soort'
               when 'wijziging' then public.mail_tk((s ->> 'bp')::numeric) || ' bp naar ' || public.mail_pc((s ->> 'tarief')::numeric) || '%'
                 || case when (s ->> 'product')::boolean then ' (ander product)' else '' end
               when 'nieuw' then 'nieuw in de lijst, ' || public.mail_pc((s ->> 'tarief')::numeric) || '%'
               when 'weg' then 'niet meer in de lijst'
               else 'terug in de lijst, ' || public.mail_pc((s ->> 'tarief')::numeric) || '%' end
               || case when (s ->> 'onzeker')::boolean then ' (in het weekeinde of een langer venster)' else '' end, ' · ')
        into bp, ander, onz, prod, nv, tip
        from jsonb_array_elements(r.x -> 'stappen') s where s ->> 'dag' = d.dag;
      if nv = 0 then cel := cel || '<td bgcolor="#F1F5F9"></td>'; continue; end if;
      niv := case when abs(bp) <= 3 then 1 when abs(bp) <= 6 then 2 when abs(bp) <= 10 then 3 else 4 end;
      bg := case when bp < 0 then (array['#DCFCE7','#86EFAC','#22C55E','#15803D'])[niv] when bp > 0 then (array['#FEE2E2','#FCA5A5','#EF4444','#B91C1C'])[niv] else '#FEF3C7' end;
      fg := case when bp < 0 then (array['#166534','#14532D','#ffffff','#ffffff'])[niv] when bp > 0 then (array['#991B1B','#7F1D1D','#ffffff','#ffffff'])[niv] else '#92400E' end;
      cel := cel || '<td bgcolor="' || bg || '" style="color:' || fg || case when bp = 0 then ';font-size:10px' else '' end || case when onz then ';border:1px dashed #64748B' else '' end
        || '" title="' || public.mail_esc((r.x ->> 'naam') || ': ' || tip) || '">'
        || case when bp <> 0 then public.mail_tk(bp) when ander is not null then ander else '±0' end
        || case when prod then '<sup style="font-size:9px">*</sup>' else '' end || '</td>';
    end loop;
    body := body || '<tr align="center" style="height:22px;font-weight:bold"><th align="left" style="font-family:Arial,sans-serif;font-size:12px;padding:0 8px 0 0;white-space:nowrap;'
      || case r.x ->> 'label' when 'eigen' then 'color:#15803D;font-weight:bold' when 'volgen' then 'color:#4F46E5;font-weight:bold' else 'color:#0F172A;font-weight:normal' end
      || '">' || public.mail_esc(r.x ->> 'naam') || '</th>'
      || cel || '<td style="padding-left:6px">' || case when coalesce((r.x ->> 'totaal')::numeric, 0) <> 0 then public.mail_tk((r.x ->> 'totaal')::numeric)
           when jsonb_array_length(r.x -> 'stappen') > 0 then '' else '–' end || '</td></tr>';
  end loop;

  select string_agg(public.mail_esc(v ->> 'naam'), ', ' order by o) into rest
    from jsonb_array_elements(g -> 'rijen') with ordinality as t(v, o)
   where jsonb_array_length(v -> 'stappen') = 0 and coalesce(v ->> 'label','') = '';

  return '<table role="presentation" cellpadding="0" cellspacing="2" style="font-family:Arial,sans-serif;font-size:12px;color:#0F172A;border-collapse:separate"><tr><th></th>' || kop
    || th || 'color:#64748B;font-weight:normal">Totaal<br>bp</th></tr>'
    || '<tr align="center" style="font-size:11px"><th align="left" style="font-family:Arial,sans-serif;font-size:11px;font-weight:normal;color:#64748B;padding:0 8px 0 0" title="Verandering van de 10-jaars swap (slotkoers), in bp">Swap 10j</th>'
    || coalesce(swr, '') || '<td style="padding-left:6px;color:#0F172A">' || coalesce(public.mail_tk(swt), '') || '</td></tr>'
    || body || '</table>'
    || case when rest is not null then '<div class="m">Niet bewogen: ' || rest || '.</div>' else '' end
    || '<div class="m"><span class="gl d2">−5</span> omlaag <span class="gl u2">+5</span> omhoog <span class="gl nw">nieuw</span> in of uit de lijst · '
    || '<span class="gl oz">&nbsp;&nbsp;</span> stap in een langer venster (weekeinde) · <sup>*</sup> ander laagste product. '
    || 'Wie het eerst bewoog staat boven. De dag is de dag waarop Moneywise de stap toonde; bij de aanbieder kan hij eerder zijn ingegaan. '
    || 'Laagste reguliere tarief per aanbieder, NHG 10 jaar vast, ' || public.mail_dm((g ->> 'van')::date) || ' t/m ' || public.mail_dm(p_datum) || '.</div>';
end $fn$;

-- ---------- Rentepaneel (rechterkolom), zoals op de weekpagina van de site
create or replace function public.mail_rente(p_datum date) returns text
 language plpgsql stable set search_path to 'public' as $fn$
declare
  k kerncijfers; pk kerncijfers; h text; d_rente int; d_swap int; d_marge int; bmin int; bmax int; plek text; mx jsonb;
  m_n int; m_neer int; m_op int; m_gem int; t5 text; g record; r record; i int; spr int; gem numeric; c jsonb; cv text; pos jsonb; kopje text; cel text;
begin
  select * into k from kerncijfers where datum = p_datum;
  h := '<a name="rente" id="rente"></a><div class="sh">Rente</div>';
  if k.datum is null then return h || '<div class="m">Geen kerncijfers voor deze week.</div>'; end if;
  select * into pk from kerncijfers where datum <= p_datum - 7 order by datum desc limit 1;
  d_rente := case when pk.rente10_ltv100 is not null and k.rente10_ltv100 is not null then round((k.rente10_ltv100 - pk.rente10_ltv100) * 100)::int end;
  d_swap  := case when pk.swap10 is not null and k.swap10 is not null then round((k.swap10 - pk.swap10) * 100)::int end;
  d_marge := case when pk.marge_bp is not null and k.marge_bp is not null then k.marge_bp - pk.marge_bp end;

  if d_rente is not null and d_swap is not null and d_marge is not null then
    h := h || '<div class="du' || case when d_marge <= -5 then ' dneg' when d_marge >= 5 then ' dpos' else '' end || '"><b>Week:</b> swap ' || public.mail_tk(d_swap)
      || ', rente ' || public.mail_tk(d_rente) || ' bp → <b>' || case when d_marge <= -5 then 'marge onder druk' when d_marge >= 5 then 'marge verruimt' else 'marge stabiel' end
      || '</b> (' || public.mail_tk(d_marge) || ' bp)</div>';
  end if;

  mx := public.rente_matrix(p_datum, 'week');
  if mx is not null and jsonb_array_length(coalesce(mx -> 'rijen', '[]')) > 0 then
    with st as (select x ->> 'naam' as naam, (x ->> 'stap')::int as stap from jsonb_array_elements(mx -> 'rijen') x where coalesce((x ->> 'stap')::int, 0) <> 0)
    select count(distinct naam), count(distinct naam) filter (where stap < 0), count(distinct naam) filter (where stap > 0), round(avg(stap))::int
      into m_n, m_neer, m_op, m_gem from st;
    h := h || '<div class="rl"><span class="sh2">Rente deze week</span><br><b>' || m_n || ' verstrekker' || case when m_n = 1 then '' else 's' end || '</b>'
      || case when m_n > 0 then ': ' || concat_ws(', ', case when m_neer > 0 then m_neer || ' verlaagd' end, case when m_op > 0 then m_op || ' verhoogd' end)
           || ' · gemiddeld ' || public.mail_tk(m_gem) || ' bp' else ' gewijzigd' end
      || ' <span class="m2">· t.o.v. ' || public.mail_dm((mx ->> 'van')::date) || '</span></div>';
  end if;

  select min(marge_bp), max(marge_bp), count(*) into bmin, bmax, i from (select marge_bp from kerncijfers where datum <= p_datum and marge_bp is not null order by datum desc limit 30) b;
  if k.marge_bp is not null and i >= 5 then
    plek := case when k.marge_bp <= bmin then 'laagste' when k.marge_bp >= bmax then 'hoogste'
                 when k.marge_bp - bmin <= (bmax - bmin) / 4.0 then 'onderste kwart' when k.marge_bp - bmin >= 3 * (bmax - bmin) / 4.0 then 'bovenste kwart' else 'midden' end;
  end if;
  cel := '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" class="kpi"><tr><td class="kc"><div class="kt">%T%</div><div class="kv">%V%</div><div class="kd">%D%</div>%X%</td></tr></table>';
  h := h || replace(replace(replace(replace(cel, '%T%', 'Hypotheekrente 10j (100% LTV)'), '%V%', public.mail_pc(k.rente10_ltv100) || '%'), '%D%', public.mail_dl(d_rente)), '%X%', '<div class="kd">gem. 5 laagste tarieven</div>')
    || replace(replace(replace(replace(cel, '%T%', 'Swaprente 10j'), '%V%', public.mail_pc(k.swap10) || '%'), '%D%', public.mail_dl(d_swap)), '%X%', '')
    || replace(replace(replace(replace(cel, '%T%', 'Rentemarge'), '%V%', coalesce(k.marge_bp::text || ' bp', 'n.b.')), '%D%', public.mail_dl(d_marge)), '%X%',
         case when plek is not null then '<div class="kd' || case when plek in ('laagste','hoogste') then ' wa' else '' end || '">30 noteringen ' || bmin || '–' || bmax || ' bp · '
           || case when plek in ('laagste','hoogste') then '<b>' || plek || ' in 30</b>' else plek end || '</div>' else '' end);

  pos := public.onze_positie(p_datum);
  if pos is not null and jsonb_array_length(coalesce(pos -> 'rijen', '[]')) > 0 then
    h := h || '<div class="sh">Positie op Moneywise · ' || public.mail_dm(nullif(pos ->> 'datum','')::date) || '</div>'
      || '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" class="ptab"><tr><th class="ph"></th><th class="ph">NHG<br>5j</th><th class="ph">NHG<br>10j</th><th class="ph">NHG<br>20j</th><th class="ph">100%<br>10j</th></tr>';
    for r in select x ->> 'naam' as naam, min(x ->> 'soort') as soort, min(o) as eerst from jsonb_array_elements(pos -> 'rijen') with ordinality as t(x, o) group by 1 order by 2, 3 loop
      h := h || '<tr><th class="pn ' || case r.soort when 'eigen' then 'e' else 'v' end || '">' || public.mail_esc(r.naam) || '</th>'
        || (select string_agg(coalesce((select '<td class="pc' || case when (x ->> 'rang')::int <= 5 then ' i5' else '' end
                 || '" title="' || public.mail_esc(r.naam) || ': ' || public.mail_pc((x ->> 'tarief')::numeric) || '% · plek ' || (x ->> 'rang') || ' van ' || (x ->> 'van') || '"><b>' || (x ->> 'rang')
                 || case when coalesce((x ->> 'stap')::int, 0) < 0 then '<span class="dn">▼</span>' when coalesce((x ->> 'stap')::int, 0) > 0 then '<span class="up">▲</span>' else '' end
                 || '</b><br><span class="m2">+' || (x ->> 'tot1') || '</span></td>'
               from jsonb_array_elements(pos -> 'rijen') x where x ->> 'naam' = r.naam and x ->> 'pagina' = p limit 1), '<td class="pc m2">–</td>'), '' order by o)
            from unnest(array['nhg_5','nhg_10','nhg_20','ltv100_10']) with ordinality as q(p, o)) || '</tr>';
    end loop;
    h := h || '</table><div class="m">Plek in de ranglijst en afstand tot #1 in bp. Vet groen = top 5; ▼▲ = stap sinds de vorige stand.</div>';
  end if;

  h := h || '<div class="sh">Top 5 laagste tarieven · 10j</div>';
  for g in select * from (values (1, 'Met NHG', k.top5_nhg), (2, '100% LTV', k.top5_ltv)) as v(o, titel, lst) order by o loop
    t5 := ''; i := 0;
    for r in select (e.value ->> 0) as naam, (e.value ->> 1)::numeric as waarde from jsonb_array_elements(coalesce(g.lst, '[]'::jsonb)) with ordinality as e(value, o) where e.o <= 5 order by e.o loop
      i := i + 1;
      t5 := t5 || '<tr><td class="tc tn">' || i || '</td><td class="tc">' || public.mail_naam(r.naam) || '</td><td class="tc tr">' || public.mail_pc(r.waarde) || '%</td></tr>';
    end loop;
    if i > 0 then
      select round((max(w) - min(w)) * 100)::int, avg(w) into spr, gem from (select (e.value ->> 1)::numeric as w from jsonb_array_elements(g.lst) with ordinality as e(value, o) where e.o <= 5) z;
      h := h || '<div class="h4">' || g.titel || '</div><table role="presentation" width="100%" cellpadding="0" cellspacing="0">' || t5
        || '<tr><td colspan="3" class="tc sp">Gemiddelde 1–5: <b>' || public.mail_pc(gem) || '%</b> · spreiding <b>' || spr || ' bp</b></td></tr></table>';
    end if;
  end loop;

  c := k.curve;
  if c is not null and c ? 'nu' and jsonb_typeof(c -> 'nu') = 'array' then
    cv := ''; i := 0;
    foreach kopje in array array['5j','10j','20j'] loop
      cv := cv || '<tr><td class="tc tn">' || kopje || '</td>'
        || (select string_agg('<td class="tc tr">' || case when jsonb_typeof(c -> s) = 'array' then public.mail_pc((c -> s ->> i)::numeric) else 'n.b.' end || '</td>', '' order by o)
            from unnest(array['nu','week','maand']) with ordinality as q(s, o)) || '</tr>';
      i := i + 1;
    end loop;
    cv := cv || '<tr><td class="tc sp"><b>steil</b></td>'
      || (select string_agg('<td class="tc sp tr"><b>' || case when jsonb_typeof(c -> s) = 'array' then round(((c -> s ->> 2)::numeric - (c -> s ->> 0)::numeric) * 100)::int || ' bp' else 'n.b.' end || '</b></td>', '' order by o)
          from unnest(array['nu','week','maand']) with ordinality as q(s, o)) || '</tr>';
    h := h || '<div class="sh">Rentecurve NHG</div><table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr><td class="tc"></td><td class="tc tr m2">nu</td><td class="tc tr m2">week</td><td class="tc tr m2">maand</td></tr>' || cv || '</table>';
  end if;

  h := h || '<div class="m mt12"><b>Hoe berekend?</b> Rente: gemiddelde van de 5 laagste tarieven 10 jaar vast bij 100% LTV (Moneywise, ' || public.mail_dm(k.rente_peil)
    || '). Swap: slot ' || public.mail_dm(k.swap_slot) || ' (BlueGamma). Marge: rente − swap, vergeleken met de laagste en hoogste marge van de laatste 30 noteringen. '
    || 'Positie en top 5: laagste reguliere tarief per aanbieder op Moneywise, zonder groene producten. Rentecurve: gemiddelde van de 5 laagste NHG-tarieven per looptijd; steilheid = 20j min 5j'
    || case when c is not null and c ? 'peil' then ' (peildata nu ' || public.mail_dm(nullif(c ->> 'peil','')::date) || ', week ' || public.mail_dm(nullif(c ->> 'week_peil','')::date) || ', maand ' || public.mail_dm(nullif(c ->> 'maand_peil','')::date) || ')' else '' end
    || '. Groen = eigen labels, blauw = gevolgd.' || case when k.bronnoot is not null then ' ' || public.mail_esc(k.bronnoot) else '' end || '</div>';
  return h;
end $fn$;

create or replace function public.week_mail(p_datum date) returns jsonb
 language plpgsql stable set search_path to 'public' as $fn$
declare
  ed editions;
  dagen text[] := array['maandag','dinsdag','woensdag','donderdag','vrijdag','zaterdag','zondag'];
  mnd text[] := array['januari','februari','maart','april','mei','juni','juli','augustus','september','oktober','november','december'];
  h text := ''; hkop text; nav text := ''; rs text; golf text; voet text; rows text; r record; g record; n int; i int;
  txt text; pre text; vz jsonb; blok text;
begin
  select * into ed from editions where soort = 'week' and datum = p_datum;
  if not found then return null; end if;

  -- ---------- middenkolom; elk blok voegt een regel aan de inhoud toe
  -- weekduiding (als de weekrun die heeft geschreven)
  rows := ''; n := 0;
  for r in select e.value as x from jsonb_array_elements(case when jsonb_typeof(ed.duiding) = 'array' then ed.duiding else '[]'::jsonb end) with ordinality as e(value, o) order by e.o loop
    n := n + 1;
    rows := rows || public.mail_row(null, null, coalesce(r.x ->> 'tekst', case when jsonb_typeof(r.x) = 'string' then r.x #>> '{}' end), null, public.mail_meta(array[public.mail_pills(r.x -> 'labels')]));
  end loop;
  if n > 0 then h := h || public.mail_block('duiding', 'Weekduiding', n, rows); nav := nav || '<a class="nl" href="#duiding">Weekduiding</a>'; end if;

  -- top 5
  rows := ''; i := 0;
  for r in select * from items where edition_id = ed.id and sectie = 'top' order by positie, id loop
    i := i + 1;
    rows := rows || public.mail_row('<span class="nr">' || i || '</span> ' || public.mail_esc(r.kop), null, r.zin,
      case when r.waarom is not null then '<b>Waarom relevant:</b> ' || public.mail_esc(r.waarom) else '' end,
      public.mail_meta(array[public.mail_pills(to_jsonb(r.labels)), public.mail_src(r.bron_naam, r.bron_url)]));
  end loop;
  if rows = '' then rows := public.mail_row(null, null, 'Geen nieuws van betekenis in deze periode.', null, null); end if;
  h := h || public.mail_block('top5', 'Top 5 van de week', i, rows);
  nav := nav || '<a class="nl" href="#top5">Top 5 van de week</a>';

  -- watchlist
  rows := ''; n := 0;
  for r in select e.value as w from jsonb_array_elements(case when jsonb_typeof(ed.watch) = 'array' then ed.watch else '[]'::jsonb end) with ordinality as e(value, o) order by e.o loop
    n := n + 1;
    rows := rows || public.mail_row(null, public.mail_esc(r.w ->> 'naam') || public.mail_arrow(r.w ->> 'richting', r.w ->> 'per'), r.w ->> 'tekst', null,
      public.mail_meta(array[case when jsonb_typeof(r.w -> 'bron') = 'array' then public.mail_src(r.w -> 'bron' ->> 0, r.w -> 'bron' ->> 1) else '' end]));
  end loop;
  if n > 0 then h := h || public.mail_block('watch', 'Watchlist', n, rows); nav := nav || '<a class="nl" href="#watch">Watchlist <span class="nc">' || n || '</span></a>'; end if;

  -- bedrijven in beeld
  rows := ''; n := 0;
  for r in select * from items where edition_id = ed.id and sectie = 'bedrijf' order by positie, id loop
    n := n + 1;
    rows := rows || public.mail_row(case when coalesce(r.kop,'') <> '' then public.mail_esc(r.kop) end, case when coalesce(r.kop,'') = '' then public.mail_esc(r.categorie) end, r.zin, null,
      public.mail_meta(array[case when coalesce(r.kop,'') <> '' then public.mail_esc(r.categorie) end, public.mail_pills(to_jsonb(r.labels)), public.mail_src(r.bron_naam, r.bron_url)]));
  end loop;
  if n > 0 then h := h || public.mail_block('bedrijven', 'Bedrijven in beeld', n, rows); nav := nav || '<a class="nl" href="#bedrijven">Bedrijven in beeld <span class="nc">' || n || '</span></a>'; end if;

  -- LinkedIn deze week (linkedin_week: geplaatst za t/m vr, plus laat gevonden posts sinds de vorige weekmail)
  rows := ''; n := 0;
  for r in select * from public.linkedin_week(ed.datum) loop
    n := n + 1;
    rows := rows || public.mail_row(null,
      public.mail_esc(r.auteur) || case when coalesce(r.functie,'') <> '' then ' <span class="fn">· ' || public.mail_esc(r.functie) || '</span>' else '' end,
      r.kern,
      case when r.waarom is not null then '<b>Waarom relevant:</b> ' || public.mail_esc(r.waarom) else '' end,
      public.mail_meta(array[public.mail_pills(to_jsonb(r.labels)), public.mail_dm((r.post_datum at time zone 'Europe/Amsterdam')::date), case when r.laat then 'eerder geplaatst, deze week gevonden' else '' end,
        public.mail_src(case when r.gevonden_via = 'media' then coalesce(r.bron_naam, 'bron') else 'Bekijk op LinkedIn' end, r.post_url)]));
  end loop;
  if n > 0 then h := h || public.mail_block('linkedin', 'LinkedIn deze week', n, rows); nav := nav || '<a class="nl" href="#linkedin">LinkedIn <span class="nc">' || n || '</span></a>'; end if;

  -- nieuws per categorie (categorieën in volgorde van eerste positie)
  rows := ''; n := 0;
  for g in select categorie, min(positie) as mp from items where edition_id = ed.id and sectie = 'nieuws' group by categorie order by min(positie), categorie loop
    rows := rows || public.mail_sg(g.categorie);
    for r in select * from items where edition_id = ed.id and sectie = 'nieuws' and categorie is not distinct from g.categorie order by positie, id loop
      n := n + 1;
      rows := rows || public.mail_row(case when coalesce(r.kop,'') <> '' then public.mail_esc(r.kop) end, null, r.zin, null,
        public.mail_meta(array[public.mail_pills(to_jsonb(r.labels)), public.mail_src(r.bron_naam, r.bron_url)]));
    end loop;
  end loop;
  if n > 0 then h := h || public.mail_block('nieuws', 'Nieuws per categorie', n, rows); nav := nav || '<a class="nl" href="#nieuws">Nieuws <span class="nc">' || n || '</span></a>'; end if;

  -- toezicht & beleid + komende data
  rows := ''; n := 0;
  for g in select categorie, min(positie) as mp from items where edition_id = ed.id and sectie = 'toezicht' group by categorie order by min(positie), categorie loop
    rows := rows || public.mail_sg(g.categorie);
    for r in select * from items where edition_id = ed.id and sectie = 'toezicht' and categorie is not distinct from g.categorie order by positie, id loop
      n := n + 1;
      rows := rows || public.mail_row(case when coalesce(r.kop,'') <> '' then public.mail_esc(r.kop) end, null, r.zin,
        case when r.impact is not null then '<b>Impact:</b> ' || public.mail_esc(r.impact) else '' end,
        public.mail_meta(array[public.mail_pills(to_jsonb(r.labels)), public.mail_src(r.bron_naam, r.bron_url)]));
    end loop;
  end loop;
  if jsonb_typeof(ed.agenda) = 'array' and jsonb_array_length(ed.agenda) > 0 then
    rows := rows || public.mail_sg('Komende data');
    for r in select e.value as a from jsonb_array_elements(ed.agenda) with ordinality as e(value, o) order by e.o loop
      rows := rows || public.mail_row(null, public.mail_esc(r.a ->> 'datum') || ' · ' || public.mail_esc(r.a ->> 'instantie'), r.a ->> 'tekst', null, public.mail_meta(array[public.mail_pills(r.a -> 'labels')]));
    end loop;
  end if;
  if rows = '' then rows := public.mail_row(null, null, 'Geen relevante toezicht- of beleidsberichten in deze periode.', null, null); end if;
  h := h || public.mail_block('toezicht', 'Toezicht &amp; beleid', nullif(n, 0), rows);
  nav := nav || '<a class="nl" href="#toezicht">Toezicht &amp; beleid' || case when n > 0 then ' <span class="nc">' || n || '</span>' else '' end || '</a>';

  -- vooruitblik
  rows := ''; n := 0;
  for r in select e.value as x from jsonb_array_elements(case when jsonb_typeof(ed.vooruitblik) = 'array' then ed.vooruitblik else '[]'::jsonb end) with ordinality as e(value, o) order by e.o loop
    n := n + 1;
    rows := rows || public.mail_row(null, public.mail_esc(r.x ->> 'datum'), r.x ->> 'tekst', null, public.mail_meta(array[public.mail_pills(r.x -> 'labels')]));
  end loop;
  if n > 0 then h := h || public.mail_block('vooruitblik', 'Vooruitblik volgende week', n, rows); nav := nav || '<a class="nl" href="#vooruitblik">Vooruitblik <span class="nc">' || n || '</span></a>'; end if;

  -- ---------- rechterkolom en onderste blok
  rs := public.mail_rente(ed.datum);
  nav := nav || '<a class="nl nr2" href="#rente">Rente</a>';
  golf := public.mail_golf(ed.datum, 14, 'nhg_10');
  vz := ed.vooruitzicht;
  rows := '';
  if jsonb_typeof(vz) = 'object' and coalesce(vz ->> 'tekst','') <> '' then
    rows := public.mail_row(null, 'Vooruitzicht:', vz ->> 'tekst', null, public.mail_meta(array[case when jsonb_typeof(vz -> 'bron') = 'array' then public.mail_src(vz -> 'bron' ->> 0, vz -> 'bron' ->> 1) else '' end]));
  end if;
  if golf <> '' then rows := rows || '<tr><td class="it">' || golf || '</td></tr>'; end if;
  blok := public.mail_block('golf', 'Wie beweegt eerst · NHG 10j · 14 dagen', null, rows);
  if blok <> '' then nav := nav || '<a class="nl nr2" href="#golf">Wie beweegt eerst</a>'; end if;

  -- ---------- kop over de hele breedte
  hkop := '<table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr><td class="hd"><div class="kk">Weekoverzicht</div><div class="tt1">Hypotheekmarkt</div></td>'
    || '<td align="right" valign="bottom" class="hd hr">Week ' || extract(week from ed.datum)::int || '<br>'
    || public.mail_esc(coalesce(ed.periode, dagen[extract(isodow from ed.datum)::int] || ' ' || extract(day from ed.datum)::int || ' ' || mnd[extract(month from ed.datum)::int] || ' ' || extract(year from ed.datum)::int))
    || '</td></tr></table>';

  -- ---------- voet
  voet := '<div class="ft">'
    || case when coalesce(ed.niet_gevonden,'') <> '' then '<b>Niet gevonden of achter betaalmuur:</b> ' || public.mail_esc(ed.niet_gevonden) || '<br>' else '' end
    || case when coalesce(ed.basis,'') <> '' then '<b>Basis:</b> ' || public.mail_esc(ed.basis) || '<br>' else '' end
    || 'Samengesteld door Claude op basis van openbare bronnen. Labels: ' || public.mail_pills('["Hypo"]') || ' hypotheekexpert · ' || public.mail_pills('["Digi"]') || ' digitalisering · '
    || public.mail_pills('["Board"]') || ' directie.</div>';

  -- ---------- preheader en omhulsel: drie kolommen als gewone tabel
  select coalesce(kop, zin) into pre from items where edition_id = ed.id and sectie = 'top' order by positie, id limit 1;
  h := '<!doctype html><html lang="nl"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="color-scheme" content="light"><title>'
    || public.mail_esc(ed.onderwerp) || '</title></head>'
    || '<body style="margin:0;padding:0;background:#EEF2F7"><div style="display:none;max-height:0;overflow:hidden;opacity:0;color:#EEF2F7">' || public.mail_esc(pre) || '</div>'
    || '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" class="bgt"><tr><td align="center" class="ot">'
    || '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" class="wrap"><tr><td>'
    || hkop
    || '<table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr>'
    || '<td width="150" valign="top" class="cn"><a name="inhoud" id="inhoud"></a><div class="nvp"><div class="nh">Inhoud</div>' || nav || '</div></td>'
    || '<td valign="top" class="cm">' || h || '</td>'
    || '<td width="282" valign="top" class="cr"><table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr><td class="rsp">' || rs || '</td></tr></table></td>'
    || '</tr></table>'
    || '<div class="onder">' || blok || voet || '</div>'
    || '</td></tr></table></td></tr></table></body></html>';
  h := regexp_replace(public.mail_inline(h), ' title="[^"]*"', '', 'g');  -- zweefteksten tonen mailprogramma's niet; scheelt ruimte

  -- ---------- platte tekst (voor mailprogramma's zonder HTML)
  txt := ed.onderwerp || E'\n\nTop 5 van de week\n';
  i := 0;
  for r in select * from items where edition_id = ed.id and sectie = 'top' order by positie, id loop
    i := i + 1;
    txt := txt || i || '. ' || coalesce(r.kop, '') || ' - ' || r.zin || coalesce(' (' || r.bron_url || ')', '') || E'\n';
  end loop;
  txt := txt || E'\nDeze nieuwsbrief is opgemaakt in HTML. Open de mail in een programma dat HTML toont om het volledige weekoverzicht te lezen.';

  return jsonb_build_object('onderwerp', ed.onderwerp, 'html', h, 'tekst', txt, 'kb', round(octet_length(h) / 1024.0),
    'items', (select count(*) from items where edition_id = ed.id), 'mail_verzonden_at', ed.mail_verzonden_at);
end $fn$;

-- Alleen de service-/postgres-rol (geplande taken via Supabase-koppeling) mag deze functies aanroepen.
revoke all on function public.week_mail(date) from public, anon, authenticated;
revoke all on function public.mail_golf(date, int, text) from public, anon, authenticated;
revoke all on function public.mail_rente(date) from public, anon, authenticated;
revoke all on function public.mail_ctx(text) from public, anon, authenticated;
revoke all on function public.mail_inline(text) from public, anon, authenticated;
