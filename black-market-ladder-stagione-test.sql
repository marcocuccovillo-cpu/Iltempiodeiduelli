-- =====================================================================
-- TEST DELLA MIGRAZIONE 066 (stagioni). SOLO su un database di PROVA vuoto, DOPO tutte le migrazioni fino alla 066.
-- Finisce con ROLLBACK: non lascia dati. Se un controllo fallisce compare un errore con il nome dello scenario.
-- =====================================================================
begin;
do $$ begin
  if exists (select 1 from public.profiles) then
    raise exception 'TEST NON ESEGUITO: questo database contiene già dati. Eseguilo solo su un database di prova vuoto. Non è stato modificato nulla.';
  end if;
end $$;
create temp table t_log (n serial, msg text);
create function pg_temp.uid(n text) returns uuid language sql immutable as $$ select md5('tempio-stagione-' || n)::uuid $$;
create function pg_temp.as_(n text) returns text language sql as $$ select set_config('request.jwt.claims', json_build_object('sub', pg_temp.uid(n), 'role', 'authenticated')::text, true) $$;
create function pg_temp.err(q text) returns text language plpgsql as $$ begin execute q; return null; exception when others then return sqlerrm; end $$;
create function pg_temp.rk(n text) returns text language sql as $$
  select tier || '/' || points || '/' || loss_streak from public.ladder_ranks where user_id = pg_temp.uid(n) and format = 'Advanced' $$;
create function pg_temp.wdl(n text) returns text language sql as $$
  select wins || '/' || draws || '/' || losses from public.ladder_ratings where user_id = pg_temp.uid(n) and format = 'Advanced' $$;
create function pg_temp.fin(id uuid, a text, b text, w text) returns void language plpgsql as $$
begin
  perform pg_temp.as_(b); perform public.ladder_respond(id, true);
  perform pg_temp.as_(a); perform public.ladder_report(id, case w when 'a' then 'challenger' else 'opponent' end, case w when 'a' then '2-0' else '0-2' end);
  perform pg_temp.as_(b); perform public.ladder_confirm(id);
end $$;
create function pg_temp.play(a text, b text, w text) returns uuid language plpgsql as $$
declare id uuid; begin perform pg_temp.as_(a); id := public.ladder_challenge(pg_temp.uid(b), 'Advanced', null, gen_random_uuid()::text); perform pg_temp.fin(id, a, b, w); return id; end $$;

do $$ declare n text; begin
  foreach n in array array['Admin','Anna','Bruno','Carla'] loop
    insert into auth.users (id, email, aud, role) values (pg_temp.uid(n), lower(n) || '@test.local', 'authenticated', 'authenticated');
    perform pg_temp.as_(n); perform public.register_profile(n); perform public.ladder_join('Advanced');
  end loop;
  update public.profiles set role = 'admin' where id = pg_temp.uid('Admin');
  perform pg_temp.as_('Admin'); perform public.admin_set_setting('ladder_max_pair_per_day', 50, 'test delle stagioni');
end $$;

do $$
declare old1 uuid; pr uuid; e text; r jsonb; st integer := coalesce(public._setting('ladder_start_elo'), 1000);
begin
  -- S1: stagione vecchia: Anna batte Bruno due volte, poi lancia una promozione (lasciata aperta)
  old1 := pg_temp.play('Anna', 'Bruno', 'a'); perform pg_temp.play('Anna', 'Bruno', 'a');
  assert pg_temp.wdl('Anna') = '2/0/0' and pg_temp.rk('Anna') = '1/2/0', format('S1: prima del reset (%s %s)', pg_temp.wdl('Anna'), pg_temp.rk('Anna'));
  update public.ladder_ranks set tier = 3, points = 3 where user_id = pg_temp.uid('Anna') and format = 'Advanced';
  update public.ladder_ranks set tier = 3 where user_id = pg_temp.uid('Carla') and format = 'Advanced';
  perform pg_temp.as_('Anna'); pr := public.ladder_promo_challenge(pg_temp.uid('Carla'), 'Advanced', null, gen_random_uuid()::text);
  assert (select promo from public.ladder_matches where id = pr), 'S1: sfida di promozione aperta';
  -- le partite della stagione vecchia risultano chiuse ieri
  perform set_config('app.ladder_correct', 'on', true);
  update public.ladder_matches set closed_at = now() - interval '1 day' where status = 'closed';
  perform set_config('app.ladder_correct', '', true);
  insert into t_log (msg) values ('OK S1 — stagione vecchia: 2 vittorie di Anna e una promozione aperta');

  -- S2: solo un amministratore, con motivazione, apre la nuova stagione
  perform pg_temp.as_('Anna'); e := pg_temp.err('select public.admin_ladder_new_season(''nuova stagione'')');
  assert e is not null, 'S2: un giocatore non può azzerare';
  perform pg_temp.as_('Admin'); e := pg_temp.err('select public.admin_ladder_new_season(''no'')');
  assert e like '%Motivazione%', format('S2: serve la motivazione (%s)', e);
  r := public.admin_ladder_new_season('Inizio prima stagione');
  assert pg_temp.wdl('Anna') = '0/0/0' and pg_temp.wdl('Bruno') = '0/0/0', format('S2: V/P/S azzerati (%s %s)', pg_temp.wdl('Anna'), pg_temp.wdl('Bruno'));
  assert not exists (select 1 from public.ladder_ratings where elo <> st), 'S2: Elo all''Elo iniziale';
  assert not exists (select 1 from public.ladder_ranks where tier <> 1 or points <> 0 or loss_streak <> 0 or promotions <> 0), 'S2: tutti Sentinella con 0 punti';
  assert not (select promo from public.ladder_matches where id = pr), 'S2: la promozione aperta diventa una sfida normale';
  assert not exists (select 1 from public.ladder_rank_log where not reverted), 'S2: lo storico dei ranghi vecchio non si annulla più';
  assert exists (select 1 from public.audit_logs where action = 'ladder_new_season'), 'S2: audit';
  assert public._setting('ladder_season_start') > 0, 'S2: inizio stagione salvato';
  insert into t_log (msg) values ('OK S2 — nuova stagione: V/P/S ed Elo azzerati, tutti Sentinella, promozioni aperte annullate, audit');

  -- S3: la vecchia promozione si gioca come sfida normale: Anna vince ma non sale di rango
  perform pg_temp.fin(pr, 'Anna', 'Carla', 'a');
  assert pg_temp.rk('Anna') = '1/1/0' and pg_temp.wdl('Anna') = '1/0/0', format('S3: vittoria normale (%s %s)', pg_temp.rk('Anna'), pg_temp.wdl('Anna'));
  insert into t_log (msg) values ('OK S3 — una vittoria dopo il reset vale 1 punto, niente promozione regalata');

  -- S4: correggere una partita della stagione vecchia non riporta indietro i conteggi
  perform pg_temp.as_('Admin'); perform public.admin_ladder_correct(old1, 'opponent', '0-2', 'correzione di prova');
  assert pg_temp.wdl('Anna') = '1/0/0' and pg_temp.wdl('Bruno') = '0/0/0', format('S4: ricalcolo solo sulla stagione (%s %s)', pg_temp.wdl('Anna'), pg_temp.wdl('Bruno'));
  assert pg_temp.wdl('Carla') = '0/0/1', format('S4: Carla (%s)', pg_temp.wdl('Carla'));
  insert into t_log (msg) values ('OK S4 — le correzioni ricalcolano solo le partite della stagione in corso');

  -- S5: annullare una partita vecchia non tocca i ranghi
  perform public.admin_ladder_cancel_closed(old1, 'annullo di prova');
  assert pg_temp.rk('Anna') = '1/1/0' and pg_temp.rk('Bruno') = '1/0/0', format('S5: ranghi intatti (%s %s)', pg_temp.rk('Anna'), pg_temp.rk('Bruno'));
  insert into t_log (msg) values ('OK S5 — annullare una partita della stagione vecchia non cambia i ranghi');
end $$;

select msg as "Risultato" from t_log order by n;
rollback;
