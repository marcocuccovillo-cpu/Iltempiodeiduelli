-- =====================================================================
-- TEST DELLA MIGRAZIONE 067 (nomi delle stagioni). SOLO su un database di PROVA vuoto, DOPO tutte le migrazioni fino alla 067.
-- Finisce con ROLLBACK: non lascia dati. Se un controllo fallisce compare un errore con il nome dello scenario.
-- =====================================================================
begin;
do $$ begin
  if exists (select 1 from public.profiles) then
    raise exception 'TEST NON ESEGUITO: questo database contiene già dati. Eseguilo solo su un database di prova vuoto. Non è stato modificato nulla.';
  end if;
end $$;
create temp table t_log (n serial, msg text);
create function pg_temp.uid(n text) returns uuid language sql immutable as $$ select md5('tempio-stagioni-' || n)::uuid $$;
create function pg_temp.as_(n text) returns text language sql as $$ select set_config('request.jwt.claims', json_build_object('sub', pg_temp.uid(n), 'role', 'authenticated')::text, true) $$;
create function pg_temp.err(q text) returns text language plpgsql as $$ begin execute q; return null; exception when others then return sqlerrm; end $$;
do $$ declare n text; begin
  foreach n in array array['Admin','Anna'] loop
    insert into auth.users (id, email, aud, role) values (pg_temp.uid(n), lower(n) || '@test.local', 'authenticated', 'authenticated');
    perform pg_temp.as_(n); perform public.register_profile(n); perform public.ladder_join('Advanced');
  end loop;
  update public.profiles set role = 'admin' where id = pg_temp.uid('Admin');
end $$;

do $$
declare e text; r jsonb; n0 integer := (select max(number) from public.ladder_seasons);
begin
  -- N1: c'è una stagione in corso col suo nome
  assert n0 >= 1 and (select name from public.ladder_seasons where number = n0) is not null, 'N1: stagione in corso';
  insert into t_log (msg) values ('OK N1 — la stagione in corso ha numero e nome');

  -- N2: rinominare: solo admin, nome valido, motivazione, audit
  perform pg_temp.as_('Anna'); e := pg_temp.err('select public.admin_ladder_season_rename(''Mia'', ''voglio un nome'')');
  assert e is not null, 'N2: un giocatore non rinomina';
  perform pg_temp.as_('Admin');
  e := pg_temp.err('select public.admin_ladder_season_rename(''X'', ''nome troppo corto'')'); assert e like '%da 2 a 32%', format('N2: nome corto (%s)', e);
  e := pg_temp.err('select public.admin_ladder_season_rename(''Alba'', ''no'')'); assert e like '%Motivazione%', format('N2: motivazione (%s)', e);
  r := public.admin_ladder_season_rename('  Alba   dei  Titani ', 'nome scelto dalla community');
  assert (select name from public.ladder_seasons where number = n0) = 'Alba dei Titani', 'N2: nome ripulito dagli spazi';
  assert exists (select 1 from public.audit_logs where action = 'ladder_season_rename'), 'N2: audit';
  insert into t_log (msg) values ('OK N2 — rinomina: solo admin, nome 2-32 caratteri, motivazione, audit');

  -- N3: nuova stagione col nome; la versione con sola motivazione dà un nome automatico
  r := public.admin_ladder_new_season('Eclissi', 'fine della prima stagione');
  assert (r->>'number')::int = n0 + 1 and r->>'name' = 'Eclissi', format('N3: nuova stagione (%s)', r);
  assert (select started_at from public.ladder_seasons where number = n0 + 1) = to_timestamp(public._setting('ladder_season_start')), 'N3: inizio allineato';
  r := public.admin_ladder_new_season('altra stagione di prova');
  assert r->>'name' = 'Stagione ' || (n0 + 2), format('N3: nome automatico (%s)', r);
  insert into t_log (msg) values ('OK N3 — nuova stagione con nome (o «Stagione N»), inizio allineato all''azzeramento');

  -- N4: tutti possono leggere le stagioni, nessuno può scriverle direttamente
  set local role anon; perform 1 from public.ladder_seasons; reset role;
  perform pg_temp.as_('Anna'); set local role authenticated;
  e := pg_temp.err('insert into public.ladder_seasons (number, name, started_at) values (99, ''Furba'', now())'); reset role;
  assert e is not null, 'N4: scrittura diretta vietata';
  insert into t_log (msg) values ('OK N4 — stagioni leggibili da tutti, scrivibili solo dalle funzioni');
end $$;

select msg as "Risultato" from t_log order by n;
rollback;
