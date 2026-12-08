-- Rechten op functies (sinds 7-12-2026)
--
-- Postgres geeft elke nieuwe functie uitvoerrecht voor PUBLIC. Daardoor konden functies die schrijven of pagina's
-- ophalen (feeds_ophalen, kerncijfers_berekenen, tarieven_opslaan, ...) worden aangeroepen met de publieke sleutel
-- uit config.js. Schrijven lukte niet (RLS), maar een aanroep kon wel uitgaande verzoeken starten.
--
-- Regel:
--   * public en anon: geen enkele functie. De site leest pas na inloggen.
--   * authenticated: alle lezende functies (de site roept er 9 aan, die gebruiken intern hulpfuncties zoals
--     weergavenaam en tarief_dag); niet de functies hieronder in "alleen_runs".
--   * De runs (execute_sql) en pg_cron draaien als eigenaar en hebben deze rechten niet nodig.
--   * Nieuwe functies: standaard geen uitvoerrecht voor public en anon (default privileges).
-- Een nieuwe functie die alleen voor de runs is: zet hem in de lijst hieronder en draai dit bestand opnieuw.

set local hm.onderhoud = 'aan';

do $r$
declare
  f record;
  alleen_runs constant text[] := array[
    -- schrijven
    'artikelen_ophalen', 'feed_verwerkt', 'feeds_ophalen', 'filter_herzien', 'import_edition', 'import_week',
    'kerncijfers_berekenen', 'linkedin_voeg_toe', 'meld_blokkade', 'run_override', 'swap_bijwerken',
    'tarief_reeks_verwerk', 'tarieven_ophalen', 'tarieven_opslaan', 'voeg_items_toe', 'wissel_top',
    -- pagina's ophalen
    'pagina_lezen', 'paginas_lezen', 'paginabronnen_ophalen', 'robots_groepen', 'robots_toegestaan', 'sitemap_links',
    -- alleen voor de runs
    'week_mail', 'run_signalen',
    -- dossiers: koppelen en bijwerken
    'dossier_koppel', 'dossier_regel_toepassen', 'dossier_bijwerken', 'dossier_werk', 'items_dossiers',
    -- lange samenvattingen: werkvoorraad en opslaan
    'samenvatting_werk', 'samenvattingen_opslaan'];
begin
  for f in select p.oid::regprocedure as sig, p.proname, p.prorettype::regtype::text as rt
             from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public' and p.prokind = 'f' loop
    execute format('revoke execute on function %s from public, anon', f.sig);
    if f.proname = any (alleen_runs) or f.rt in ('trigger', 'event_trigger') then
      execute format('revoke execute on function %s from authenticated', f.sig);
    else
      execute format('grant execute on function %s to authenticated', f.sig);
    end if;
  end loop;
end $r$;

alter default privileges for role postgres in schema public revoke execute on functions from public, anon;
