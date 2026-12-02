-- Kerncijfers zonder AI (voorstel 4), in schaduw sinds 2-12-2026
--
-- De database leest de Moneywise-pagina's (5, 10, 20 jaar NHG en 10 jaar 100% LTV) en BlueGamma (10-jaars swap)
-- zelf uit en berekent top 5, rente 100% LTV, marge en NHG-curve met dezelfde regels als opdracht D van de dagrun:
--   * per aanbieder het laagste reguliere tarief (geen groen/energielabel/duurzaam); zelfde product twee keer: het hogere
--   * gelijke tarieven: eerst Centraal Beheer, Attens, Syntrus; daarna alfabetisch
--   * rente 100% LTV = gemiddelde top 5; marge = rente - swap; curve = gemiddelde 5 laagste NHG 5/10/20 jaar
--   * week/maand van de curve uit de echte kerncijfers van ~7 en ~28-31 dagen terug
-- Het resultaat gaat naar kerncijfers_schaduw (niet naar kerncijfers). kerncijfers_vergelijk(datum) toont de
-- verschillen met wat de dagrun opsloeg. Na een week zonder verschillen kan opdracht D zijn rekenwerk overlaten aan
-- de database.

set local hm.onderhoud = 'aan';

create table if not exists public.kerncijfers_schaduw (
  datum date primary key,
  rente10_ltv100 numeric,
  rente_peil date,
  swap10 numeric,
  swap_slot date,
  marge_bp int,
  top5_stand date,
  top5_nhg jsonb,
  top5_ltv jsonb,
  curve jsonb,
  bronnoot text,
  fouten text[] not null default '{}',
  pagina_tellingen jsonb,
  berekend_at timestamptz not null default now()
);
alter table public.kerncijfers_schaduw enable row level security;
revoke all on public.kerncijfers_schaduw from anon, authenticated;

-- "1 december 2026" -> 2026-12-01
create or replace function public.nl_datum(t text)
 returns date language sql immutable set search_path to 'public'
as $f$
  select make_date(m[3]::int,
                   array_position(array['januari','februari','maart','april','mei','juni','juli','augustus',
                                        'september','oktober','november','december'], lower(m[2])),
                   m[1]::int)
    from regexp_match(t, '(\d{1,2}) (januari|februari|maart|april|mei|juni|juli|augustus|september|oktober|november|december) (\d{4})', 'i') m
$f$;

-- Weergavenaam zoals in kerncijfers (Tulp, Lloyds, Rabobank, Munt, ...)
create or replace function public.weergavenaam(a text)
 returns text language sql immutable set search_path to 'public'
as $f$
  select case when a ~* '^rabobank' then 'Rabobank' else public.korte_naam(a) end
$f$;

-- Moneywise-tariefpagina (tekst uit pagina_cache) -> {stand, verwacht, gevonden, regels:[[aanbieder, product, tarief]], fout}
create or replace function public.moneywise_lezen(p_tekst text)
 returns jsonb language plpgsql immutable set search_path to 'public'
as $f$
declare res jsonb; n_verwacht int; n int; stand date;
begin
  stand := public.nl_datum(substring(p_tekst from '(?i)bijgewerkt op ([^\n]{6,30})'));
  n_verwacht := substring(p_tekst from '(\d+) aanbieders')::int;
  with l as (select x, r from regexp_split_to_table(p_tekst, '\n') with ordinality t(x, r)),
  kop as (select min(r) r0 from l where x = 'Actie'),
  tar as (select l.r, l.x, lag(l.r) over (order by l.r) vorige from l, kop where l.r > kop.r0 and l.x ~ '^\d+,\d{2}%$'),
  blok as (select t.r, replace(replace(t.x, '%', ''), ',', '.')::numeric tarief,
                  coalesce(t.vorige + 3, (select r0 from kop) + 1) s from tar t)
  select jsonb_agg(jsonb_build_array(
           (select l.x from l where l.r = b.s),
           coalesce((select l.x from l where l.r = b.s + 1 and l.x <> 'Voorwaarden' and b.s + 1 < b.r), ''),
           b.tarief) order by b.r)
    into res from blok b;
  n := coalesce(jsonb_array_length(res), 0);
  return jsonb_build_object('stand', stand, 'verwacht', n_verwacht, 'gevonden', n, 'regels', coalesce(res, '[]'::jsonb),
    'fout', case when stand is null then 'geen standdatum gevonden'
                 when n_verwacht is null or n <> n_verwacht then format('aantal klopt niet: %s gevonden, %s verwacht', n, n_verwacht) end);
end $f$;

-- Top 5 uit Moneywise-regels, met de regels van opdracht D
create or replace function public.top5_uit_regels(p_regels jsonb)
 returns jsonb language sql immutable set search_path to 'public'
as $f$
  with r as (select e->>0 a, e->>1 p, (e->>2)::numeric t from jsonb_array_elements(p_regels) e),
  dp as (select a, p, max(t) t from r group by 1, 2),
  reg as (select a, min(t) t from dp where p !~* '(groen|energielabel|duurza)' group by a),
  ord as (select a, t, row_number() over (order by t,
            case a when 'Centraal Beheer' then 1 when 'Attens Hypotheken' then 2 when 'Syntrus' then 3 else 4 end,
            lower(public.weergavenaam(a))) rn from reg)
  select jsonb_agg(jsonb_build_array(public.weergavenaam(a), t) order by rn) from ord where rn <= 5
$f$;

create or replace function public.gem_top5(p_top5 jsonb)
 returns numeric language sql immutable set search_path to 'public'
as $f$
  select case when jsonb_array_length(p_top5) = 5 then round(avg((e->>1)::numeric), 2) end from jsonb_array_elements(p_top5) e
$f$;

-- BlueGamma 10-jaars swap: eerste dagregel "30 Nov 2026 | 3.31% | -3 bp"
create or replace function public.bluegamma_lezen(p_tekst text)
 returns jsonb language sql immutable set search_path to 'public'
as $f$
  select jsonb_build_object('nu', m[2]::numeric, 'slot', to_date(m[1], 'DD Mon YYYY'))
    from regexp_match(p_tekst, '\n(\d{1,2} [A-Z][a-z]{2} \d{4}) \| ([0-9.]+)%') m
$f$;

create or replace function public.kerncijfers_berekenen(p_datum date default current_date, p_ophalen boolean default true)
 returns jsonb language plpgsql set search_path to 'public'
as $f$
declare
  mw constant text := 'https://www.moneywise.nl/hypotheek/rente/annuiteit/';
  u_nhg5 text := mw || '5-jaar-rentevast/nhg/';
  u_nhg10 text := mw || '10-jaar-rentevast/nhg/';
  u_nhg20 text := mw || '20-jaar-rentevast/nhg/';
  u_ltv text := mw || '10-jaar-rentevast/100/';
  u_bg text := 'https://www.bluegamma.io/euribor-swap-rates/10-year-euribor-swap-rate';
  p5 jsonb; p10 jsonb; p20 jsonb; pl jsonb; sw jsonb;
  t_nhg jsonb; t_ltv jsonb; c5 jsonb; c20 jsonb; rente numeric; nu jsonb; wk record; mnd record;
  fouten text[] := '{}'; noot text; stand date;
begin
  if p_ophalen then
    perform public.paginas_lezen(array[u_nhg5, u_nhg10, u_nhg20, u_ltv, u_bg], 0, 2);
  end if;
  select public.moneywise_lezen(c.tekst) into p5  from pagina_cache c where c.url_norm = public.norm_url(u_nhg5)  and c.uitkomst = 'ok';
  select public.moneywise_lezen(c.tekst) into p10 from pagina_cache c where c.url_norm = public.norm_url(u_nhg10) and c.uitkomst = 'ok';
  select public.moneywise_lezen(c.tekst) into p20 from pagina_cache c where c.url_norm = public.norm_url(u_nhg20) and c.uitkomst = 'ok';
  select public.moneywise_lezen(c.tekst) into pl  from pagina_cache c where c.url_norm = public.norm_url(u_ltv)   and c.uitkomst = 'ok';
  select public.bluegamma_lezen(c.tekst) into sw  from pagina_cache c where c.url_norm = public.norm_url(u_bg)    and c.uitkomst = 'ok';

  if p5 is null or p5->>'fout' is not null then fouten := fouten || ('nhg_5: ' || coalesce(p5->>'fout', 'pagina niet gelezen')); end if;
  if p10 is null or p10->>'fout' is not null then fouten := fouten || ('nhg_10: ' || coalesce(p10->>'fout', 'pagina niet gelezen')); end if;
  if p20 is null or p20->>'fout' is not null then fouten := fouten || ('nhg_20: ' || coalesce(p20->>'fout', 'pagina niet gelezen')); end if;
  if pl is null or pl->>'fout' is not null then fouten := fouten || ('ltv100_10: ' || coalesce(pl->>'fout', 'pagina niet gelezen')); end if;
  if sw is null then fouten := fouten || 'swap: BlueGamma niet gelezen'::text; end if;

  if p10->>'fout' is null then t_nhg := public.top5_uit_regels(p10->'regels'); end if;
  if pl->>'fout' is null then t_ltv := public.top5_uit_regels(pl->'regels'); end if;
  rente := public.gem_top5(t_ltv);
  if p5->>'fout' is null and p10->>'fout' is null and p20->>'fout' is null then
    c5 := public.top5_uit_regels(p5->'regels'); c20 := public.top5_uit_regels(p20->'regels');
    nu := jsonb_build_array(public.gem_top5(c5), public.gem_top5(t_nhg), public.gem_top5(c20));
  end if;

  select k.datum, k.curve into wk from kerncijfers k
   where k.datum <= p_datum - 7 and k.curve->>'bron' = 'moneywise' and k.curve->'nu' is not null order by k.datum desc limit 1;
  select k.datum, k.curve into mnd from kerncijfers k
   where k.datum between p_datum - 31 and p_datum - 28 and k.curve->>'bron' = 'moneywise' and k.curve->'nu' is not null order by k.datum desc limit 1;

  stand := greatest((p10->>'stand')::date, (pl->>'stand')::date);
  noot := format('Berekend door de database uit Moneywise (stand %s) en BlueGamma.', to_char(stand, 'DD-MM-YYYY'));
  if least((p5->>'stand')::date, (p10->>'stand')::date, (p20->>'stand')::date, (pl->>'stand')::date) < p_datum - 3 then
    noot := 'Let op: een Moneywise-pagina is ouder dan 3 dagen. ' || noot;
  end if;

  insert into kerncijfers_schaduw (datum, rente10_ltv100, rente_peil, swap10, swap_slot, marge_bp, top5_stand, top5_nhg, top5_ltv,
                                   curve, bronnoot, fouten, pagina_tellingen, berekend_at)
  values (p_datum, rente, (pl->>'stand')::date, (sw->>'nu')::numeric, (sw->>'slot')::date,
          round((rente - (sw->>'nu')::numeric) * 100)::int, stand, t_nhg, t_ltv,
          case when nu is not null then jsonb_build_object('nu', nu, 'bron', 'moneywise',
               'peil', greatest((p5->>'stand')::date, (p10->>'stand')::date, (p20->>'stand')::date),
               'week', wk.curve->'nu', 'week_peil', wk.curve->>'peil', 'maand', mnd.curve->'nu', 'maand_peil', mnd.curve->>'peil') end,
          noot, fouten,
          jsonb_build_object('nhg_5', p5 - 'regels', 'nhg_10', p10 - 'regels', 'nhg_20', p20 - 'regels', 'ltv100_10', pl - 'regels'),
          now())
  on conflict (datum) do update set rente10_ltv100 = excluded.rente10_ltv100, rente_peil = excluded.rente_peil,
    swap10 = excluded.swap10, swap_slot = excluded.swap_slot, marge_bp = excluded.marge_bp, top5_stand = excluded.top5_stand,
    top5_nhg = excluded.top5_nhg, top5_ltv = excluded.top5_ltv, curve = excluded.curve, bronnoot = excluded.bronnoot,
    fouten = excluded.fouten, pagina_tellingen = excluded.pagina_tellingen, berekend_at = excluded.berekend_at;

  return jsonb_build_object('datum', p_datum, 'rente10_ltv100', rente, 'swap10', sw->'nu', 'top5_nhg', t_nhg, 'top5_ltv', t_ltv,
                            'curve', nu, 'fouten', to_jsonb(fouten));
end $f$;
revoke execute on function public.kerncijfers_berekenen(date, boolean) from anon, authenticated;

-- Verschillen tussen de dagrun (kerncijfers) en de database (kerncijfers_schaduw)
create or replace function public.kerncijfers_vergelijk(p_datum date default current_date)
 returns jsonb language sql stable set search_path to 'public'
as $f$
  select jsonb_strip_nulls(jsonb_build_object(
    'datum', p_datum,
    'dagrun', k.datum is not null, 'database', s.datum is not null,
    'rente10_ltv100', case when k.rente10_ltv100 is distinct from s.rente10_ltv100 then jsonb_build_array(k.rente10_ltv100, s.rente10_ltv100) end,
    'swap10', case when k.swap10 is distinct from s.swap10 then jsonb_build_array(k.swap10, s.swap10) end,
    'marge_bp', case when k.marge_bp is distinct from s.marge_bp then jsonb_build_array(k.marge_bp, s.marge_bp) end,
    'top5_nhg', case when k.top5_nhg is distinct from s.top5_nhg then jsonb_build_array(k.top5_nhg, s.top5_nhg) end,
    'top5_ltv', case when k.top5_ltv is distinct from s.top5_ltv then jsonb_build_array(k.top5_ltv, s.top5_ltv) end,
    'curve_nu', case when k.curve->'nu' is distinct from s.curve->'nu' then jsonb_build_array(k.curve->'nu', s.curve->'nu') end,
    'curve_week', case when k.curve->'week' is distinct from s.curve->'week' then jsonb_build_array(k.curve->'week', s.curve->'week') end,
    'stand', case when k.top5_stand is distinct from s.top5_stand then jsonb_build_array(k.top5_stand, s.top5_stand) end,
    'fouten_database', case when cardinality(s.fouten) > 0 then to_jsonb(s.fouten) end,
    'gelijk', k.rente10_ltv100 is not distinct from s.rente10_ltv100 and k.swap10 is not distinct from s.swap10
              and k.top5_nhg is not distinct from s.top5_nhg and k.top5_ltv is not distinct from s.top5_ltv
              and k.curve->'nu' is not distinct from s.curve->'nu'))
  from (select p_datum d) x
  left join kerncijfers k on k.datum = x.d
  left join kerncijfers_schaduw s on s.datum = x.d
$f$;

-- Elke werkdag om 06:45 (Amsterdam, wintertijd: 05:45 UTC), vóór de feedrun en de dagrun.
-- De dagrun leest dezelfde pagina's daarna uit de cache (2 uur), zodat beide dezelfde stand zien.
select cron.unschedule('kerncijfers-schaduw') where exists (select 1 from cron.job where jobname = 'kerncijfers-schaduw');
select cron.schedule('kerncijfers-schaduw', '45 5 * * 1-5', $c$select public.kerncijfers_berekenen(current_date)$c$);
