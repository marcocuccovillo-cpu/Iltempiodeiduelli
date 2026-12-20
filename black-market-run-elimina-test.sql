-- =====================================================================
-- TEST DELLA MIGRAZIONE 071 (eliminare un torneo RUN). SOLO su un database di PROVA vuoto, DOPO tutte le migrazioni fino alla 071.
-- Finisce con ROLLBACK: non lascia dati. Se un controllo fallisce compare un errore con il nome dello scenario.
-- =====================================================================
begin;
do $$ begin
  if exists (select 1 from public.profiles) then
    raise exception 'TEST NON ESEGUITO: questo database contiene già dati. Eseguilo solo su un database di prova vuoto. Non è stato modificato nulla.';
  end if;
end $$;
create temp table t_log (n serial, msg text);
create function pg_temp.uid(n text) returns uuid language sql immutable as $$ select md5('tempio-del-' || n)::uuid $$;
create function pg_temp.as_(n text) returns text language sql as $$ select set_config('request.jwt.claims', json_build_object('sub', pg_temp.uid(n), 'role', 'authenticated')::text, true) $$;
create function pg_temp.err(q text) returns text language plpgsql as $$ begin execute q; return null; exception when others then return sqlerrm; end $$;
create function pg_temp.elo(n text) returns integer language sql as $$ select elo from public.ladder_ratings where user_id = pg_temp.uid(n) and format = 'Advanced' $$;

do $$ declare n text; begin
  foreach n in array array['Anna','Bruno'] loop
    insert into auth.users (id, email, aud, role) values (pg_temp.uid(n), lower(n) || '@test.local', 'authenticated', 'authenticated');
    perform pg_temp.as_(n); perform public.register_profile(n);
  end loop;
end $$;

-- D1: eliminare un torneo con partite riporta l'Elo, archivia le segnalazioni e libera il limite giornaliero
do $$ declare t1 jsonb; t2 jsonb; r jsonb; e0 integer; e text; begin
  perform pg_temp.as_('Anna');
  t1 := public.run_tournament_create('Advanced', 'Negozio A', null, 'Yubel', null, 'del-test-0001');
  e0 := coalesce(pg_temp.elo('Anna'), 1000);
  perform public.run_match_add((t1->>'id')::uuid, null, null, 'Mario', 'Snake-Eye', true, '2-0', null, 'del-test-m001');
  perform public.run_match_add((t1->>'id')::uuid, null, null, 'Luigi', 'Branded', false, '2-1', null, 'del-test-m002');
  if pg_temp.elo('Anna') <= e0 then raise exception 'D1 FALLITO: le vittorie non alzano l''Elo'; end if;
  t2 := public.run_tournament_create('Advanced', 'Negozio B', null, 'Yubel', null, 'del-test-0002');
  e := pg_temp.err('select public.run_tournament_create(''Advanced'', ''Negozio C'', null, ''Yubel'', null, ''del-test-0003'')');
  if e is null then raise exception 'D1 FALLITO: limite giornaliero non applicato'; end if;
  perform pg_temp.as_('Bruno'); perform public.run_report((t1->>'id')::uuid, null, 'non credo sia vero');
  e := pg_temp.err(format('select public.run_tournament_delete(%L)', t1->>'id'));
  if e is null or e not like '%non trovato%' then raise exception 'D1 FALLITO: eliminato da un altro (%)', e; end if;
  perform pg_temp.as_('Anna');
  r := public.run_tournament_delete((t1->>'id')::uuid);
  if (r->>'matches')::integer <> 2 or (r->>'elo')::integer <> e0 then raise exception 'D1 FALLITO: risultato %, Elo atteso %', r, e0; end if;
  if exists (select 1 from public.run_matches where tournament_id = (t1->>'id')::uuid and status = 'active') then raise exception 'D1 FALLITO: partite ancora attive'; end if;
  if exists (select 1 from public.run_reports where tournament_id = (t1->>'id')::uuid and status = 'open') then raise exception 'D1 FALLITO: segnalazione aperta'; end if;
  if (select run_tournaments from public.ladder_rank_standings_v where user_id = pg_temp.uid('Anna') and format = 'Advanced') <> 1 then raise exception 'D1 FALLITO: conteggio tornei in classifica'; end if;
  perform public.run_tournament_create('Advanced', 'Negozio C', null, 'Yubel', null, 'del-test-0004');   -- il limite si è liberato
  e := pg_temp.err(format('select public.run_tournament_delete(%L)', t1->>'id'));
  if e is null then raise exception 'D1 FALLITO: eliminato due volte'; end if;
  insert into t_log (msg) values ('D1 ok');
end $$;

-- D2: un torneo chiuso o annullato dallo staff non si elimina
do $$ declare t1 jsonb; e text; begin
  perform pg_temp.as_('Bruno');
  t1 := public.run_tournament_create('Advanced', 'Negozio A', null, 'Maliss', null, 'del-test-0005');
  update public.run_tournaments set played_on = played_on - 2 where id = (t1->>'id')::uuid;
  e := pg_temp.err(format('select public.run_tournament_delete(%L)', t1->>'id'));
  if e is null or e not like '%chiuso%' then raise exception 'D2 FALLITO: torneo chiuso eliminato (%)', e; end if;
  update public.run_tournaments set played_on = played_on + 2, status = 'annulled' where id = (t1->>'id')::uuid;
  e := pg_temp.err(format('select public.run_tournament_delete(%L)', t1->>'id'));
  if e is null or e not like '%annullato%' then raise exception 'D2 FALLITO: torneo annullato eliminato (%)', e; end if;
  insert into t_log (msg) values ('D2 ok');
end $$;

select msg as esito from t_log order by n;
rollback;
