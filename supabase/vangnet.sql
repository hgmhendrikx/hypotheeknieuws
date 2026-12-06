-- Vangnet tegen schade door een AI-run die een kwaadaardige webpagina heeft gelezen (sinds 2-12-2026)
-- Beveiliging laag 3 uit het document "Hypotheekmarkt: 15 verbeteringen van vijf experts" (tab Uitwerking).
--
-- Wat het doet:
--   1. wijzigingslog: bij elke update en delete op de inhoudstabellen wordt de oude rij als jsonb bewaard
--      (90 dagen), zodat elke wijziging terug te draaien is.
--   2. weiger_massa: een statement dat meer rijen verwijdert dan de runs normaal doen, wordt geweigerd;
--      truncate wordt altijd geweigerd.
--   3. bewaak_ddl: DROP, ALTER TABLE, CREATE (OR REPLACE) FUNCTION, CREATE TRIGGER en policywijzigingen in
--      schema public worden geweigerd, behalve in een onderhoudssessie.
--
-- Onderhoud (eigen migraties, bewust grote verwijderingen): begin de transactie met
--   set local hm.onderhoud = 'aan';
-- Tegen een aanvaller met postgres-rechten is dit geen waterdichte blokkade (die kan het vangnet ook
-- uitzetten); het doel is dat een generieke aanval faalt en dat alles herstelbaar is.

set local hm.onderhoud = 'aan';  -- zodat dit bestand ook opnieuw kan draaien als het vangnet al actief is

-- 1. Wijzigingslog ---------------------------------------------------------------------------------------
create table if not exists public.wijzigingslog (
  id bigint generated always as identity primary key,
  tijd timestamptz not null default now(),
  tabel text not null,
  actie text not null,
  oud jsonb,
  nieuw jsonb,
  rol text not null default current_user,
  txid bigint not null default txid_current()
);
create index if not exists wijzigingslog_tijd_idx on public.wijzigingslog (tijd);
alter table public.wijzigingslog enable row level security;
revoke all on public.wijzigingslog from anon, authenticated;

create or replace function public.log_wijziging()
 returns trigger language plpgsql security definer set search_path to 'public'
as $f$
begin
  insert into wijzigingslog (tabel, actie, oud, nieuw)
  values (tg_table_name, tg_op, to_jsonb(old), case when tg_op = 'UPDATE' then to_jsonb(new) end);
  return null;
end $f$;

do $d$
declare t text;
begin
  foreach t in array array['items','editions','kerncijfers','tarieven','linkedin_accounts','linkedin_posts','geblokkeerde_domeinen'] loop
    execute format('drop trigger if exists %I on public.%I', t || '_log', t);
    execute format('create trigger %I after update or delete on public.%I for each row execute function public.log_wijziging()', t || '_log', t);
  end loop;
end $d$;

-- bronnen: alleen wijzigingen in de instellingen loggen, niet de statusvelden die elk uur veranderen
drop trigger if exists bronnen_log on public.bronnen;
create trigger bronnen_log after update on public.bronnen for each row
  when ((to_jsonb(old) - array['laatste_ok','laatste_fout','laatste_aantal','geverifieerd_op'])
        is distinct from (to_jsonb(new) - array['laatste_ok','laatste_fout','laatste_aantal','geverifieerd_op']))
  execute function public.log_wijziging();
drop trigger if exists bronnen_log_delete on public.bronnen;
create trigger bronnen_log_delete after delete on public.bronnen for each row execute function public.log_wijziging();

-- 2. Massaverwijdering weigeren -----------------------------------------------------------------------------
create or replace function public.weiger_massa()
 returns trigger language plpgsql set search_path to 'public'
as $f$
declare n int; grens int := tg_argv[0]::int;
begin
  if coalesce(current_setting('hm.onderhoud', true), '') = 'aan' then return null; end if;
  if tg_op = 'TRUNCATE' then
    raise exception 'Vangnet: truncate op % geweigerd (onderhoud: set local hm.onderhoud = ''aan'')', tg_table_name;
  end if;
  select count(*) into n from oud;
  if n > grens then
    raise exception 'Vangnet: % rijen verwijderen uit % geweigerd (grens %; onderhoud: set local hm.onderhoud = ''aan'')',
      n, tg_table_name, grens;
  end if;
  return null;
end $f$;

do $d$
declare r record;
begin
  -- grenzen ruim boven wat de runs normaal verwijderen (op 2-12: max 19 berichten per editie, 33 tarieven per pagina)
  for r in select * from (values ('items',40),('editions',1),('kerncijfers',1),('tarieven',80),
                                 ('bronnen',0),('linkedin_accounts',2),('linkedin_posts',5)) v(t, grens) loop
    execute format('drop trigger if exists %I on public.%I', r.t || '_geen_massa', r.t);
    execute format('create trigger %I after delete on public.%I referencing old table as oud for each statement execute function public.weiger_massa(%s)',
                   r.t || '_geen_massa', r.t, r.grens);
    execute format('drop trigger if exists %I on public.%I', r.t || '_geen_truncate', r.t);
    execute format('create trigger %I before truncate on public.%I for each statement execute function public.weiger_massa(0)',
                   r.t || '_geen_truncate', r.t);
  end loop;
end $d$;

-- Opruimen: wijzigingslog 90 dagen bewaren
select cron.unschedule('wijzigingslog-opruimen') where exists (select 1 from cron.job where jobname = 'wijzigingslog-opruimen');
select cron.schedule('wijzigingslog-opruimen', '15 3 * * *',
  $c$delete from public.wijzigingslog where tijd < now() - interval '90 days'$c$);

-- 3. Schemawijzigingen in public alleen in onderhoud --------------------------------------------------------
create or replace function public.bewaak_ddl()
 returns event_trigger language plpgsql set search_path to 'public', 'pg_catalog'
as $f$
declare geraakt text;
begin
  -- alleen de rollen die via de API of de AI-runs binnenkomen; interne Supabase-rollen niet
  if current_user not in ('postgres', 'authenticated', 'anon', 'service_role') then return; end if;
  if coalesce(current_setting('hm.onderhoud', true), '') = 'aan' then return; end if;
  if tg_event = 'sql_drop' then
    select string_agg(object_type || ' ' || coalesce(object_identity, object_name), ', ') into geraakt
      from pg_event_trigger_dropped_objects()
     where schema_name = 'public' and not is_temporary;
  else
    select string_agg(command_tag || ' ' || object_identity, ', ') into geraakt
      from pg_event_trigger_ddl_commands()
     where schema_name = 'public'
       and command_tag in ('ALTER TABLE', 'CREATE FUNCTION', 'ALTER FUNCTION', 'CREATE TRIGGER',
                           'CREATE POLICY', 'ALTER POLICY', 'ALTER TRIGGER', 'CREATE RULE');
  end if;
  if geraakt is not null then
    raise exception 'Vangnet: schemawijziging in public geweigerd (%). Onderhoud: set local hm.onderhoud = ''aan''', geraakt;
  end if;
end $f$;

drop event trigger if exists hm_bewaak_ddl_end;
create event trigger hm_bewaak_ddl_end on ddl_command_end execute function public.bewaak_ddl();
drop event trigger if exists hm_bewaak_ddl_drop;
create event trigger hm_bewaak_ddl_drop on sql_drop execute function public.bewaak_ddl();
