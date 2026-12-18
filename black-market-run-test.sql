-- =====================================================================
-- TEST DELLA MIGRAZIONE 068 (RUN ed Elo a fasce). SOLO su un database di PROVA vuoto, DOPO tutte le migrazioni fino alla 068.
-- Finisce con ROLLBACK: non lascia dati. Se un controllo fallisce compare un errore con il nome dello scenario.
-- =====================================================================
begin;
do $$ begin
  if exists (select 1 from public.profiles) then
    raise exception 'TEST NON ESEGUITO: questo database contiene già dati. Eseguilo solo su un database di prova vuoto. Non è stato modificato nulla.';
  end if;
end $$;
create temp table t_log (n serial, msg text);
create function pg_temp.uid(n text) returns uuid language sql immutable as $$ select md5('tempio-run-' || n)::uuid $$;
create function pg_temp.as_(n text) returns text language sql as $$ select set_config('request.jwt.claims', json_build_object('sub', pg_temp.uid(n), 'role', 'authenticated')::text, true) $$;
create function pg_temp.err(q text) returns text language plpgsql as $$ begin execute q; return null; exception when others then return sqlerrm; end $$;
create function pg_temp.elo(n text) returns integer language sql as $$ select elo from public.ladder_ratings where user_id = pg_temp.uid(n) and format = 'Advanced' $$;
create function pg_temp.play(a text, b text, w text) returns uuid language plpgsql as $$
declare id uuid; begin
  perform pg_temp.as_(a); id := public.ladder_challenge(pg_temp.uid(b), 'Advanced', null, gen_random_uuid()::text);
  perform pg_temp.as_(b); perform public.ladder_respond(id, true);
  perform pg_temp.as_(a); perform public.ladder_report(id, case w when 'a' then 'challenger' else 'opponent' end, case w when 'a' then '2-0' else '0-2' end);
  perform pg_temp.as_(b); perform public.ladder_confirm(id);
  return id; end $$;

do $$ declare n text; begin
  foreach n in array array['Admin','Anna','Bruno','Carla'] loop
    insert into auth.users (id, email, aud, role) values (pg_temp.uid(n), lower(n) || '@test.local', 'authenticated', 'authenticated');
    perform pg_temp.as_(n); perform public.register_profile(n);
  end loop;
  perform pg_temp.as_('Anna'); perform public.ladder_join('Advanced');
  perform pg_temp.as_('Bruno'); perform public.ladder_join('Advanced');
  update public.profiles set role = 'admin' where id = pg_temp.uid('Admin');
  perform pg_temp.as_('Admin'); perform public.admin_set_setting('ladder_max_pair_per_day', 50, 'test della RUN');
end $$;

-- E1: i ranghi sono fasce di Elo; le sfide muovono l'Elo di entrambi; niente promozione
do $$ declare id uuid; e text; a0 integer; b0 integer; begin
  id := pg_temp.play('Anna', 'Bruno', 'a');
  a0 := pg_temp.elo('Anna'); b0 := pg_temp.elo('Bruno');
  if a0 <= 1000 or b0 >= 1000 or a0 + b0 <> 2000 then raise exception 'E1 FALLITO: Elo sfida %/%', a0, b0; end if;
  update public.ladder_ratings set elo = 1250 where user_id = pg_temp.uid('Anna') and format = 'Advanced';
  if (select tier from public.ladder_rank_standings_v where user_id = pg_temp.uid('Anna') and format = 'Advanced') <> 3
     or (select rank_name from public.ladder_rank_standings_v where user_id = pg_temp.uid('Anna') and format = 'Advanced') <> public.ladder_rank_name(3)
     or (select next_elo from public.ladder_rank_standings_v where user_id = pg_temp.uid('Anna') and format = 'Advanced') <> 1300
     or (select tier from public.ladder_ranks where user_id = pg_temp.uid('Anna') and format = 'Advanced') <> 3 then raise exception 'E1 FALLITO: fascia 1250'; end if;
  if not exists (select 1 from public.notifications where user_id = pg_temp.uid('Anna') and kind = 'ladder_rank') then raise exception 'E1 FALLITO: manca la notifica di rango'; end if;
  if (select position from public.ladder_rank_standings_v where user_id = pg_temp.uid('Anna') and format = 'Advanced') <> 1 then raise exception 'E1 FALLITO: posizione'; end if;
  perform pg_temp.as_('Anna'); e := pg_temp.err($q$select public.ladder_promo_challenge(pg_temp.uid('Bruno'), 'Advanced', null, gen_random_uuid()::text)$q$);
  if e is null or e not like '%promozione non esiste%' then raise exception 'E1 FALLITO: promozione ancora possibile (%)', e; end if;
  perform public._ladder_rebuild('Advanced');   -- il ricalcolo riporta Anna al valore delle partite vere
  if pg_temp.elo('Anna') <> a0 then raise exception 'E1 FALLITO: ricalcolo %', pg_temp.elo('Anna'); end if;
  insert into t_log (msg) values ('OK E1 — rango = fascia di Elo, sfide su entrambi, niente promozione, notifica al cambio di rango');
end $$;

-- R1: torneo solo con la data di oggi, limite giornaliero, iscrizione automatica
do $$ declare t jsonb; t2 jsonb; e text; begin
  perform pg_temp.as_('Carla');
  t := public.run_tournament_create('Advanced', 'Games Academy', 'Torneo del venerdì', 'Snake-Eye', 16, 'run-test-0001');
  if (t->>'played_on')::date <> (now() at time zone 'Europe/Rome')::date then raise exception 'R1 FALLITO: data %', t->>'played_on'; end if;
  t2 := public.run_tournament_create('Advanced', 'Games Academy', null, 'Snake-Eye', null, 'run-test-0001');
  if t2->>'id' <> t->>'id' then raise exception 'R1 FALLITO: richiesta ripetuta crea un doppione'; end if;
  if not exists (select 1 from public.ladder_ranks where user_id = pg_temp.uid('Carla') and format = 'Advanced') then raise exception 'R1 FALLITO: Carla non è in classifica'; end if;
  perform public.run_tournament_create('Edison', 'Fumetteria', null, 'Blue-Eyes', null, 'run-test-0002');
  e := pg_temp.err($q$select public.run_tournament_create('Advanced', 'Altro', null, 'Snake-Eye', null, 'run-test-0003')$q$);
  if e is null or e not like '%tornei oggi%' then raise exception 'R1 FALLITO: limite giornaliero (%)', e; end if;
  e := pg_temp.err($q$select public.run_tournament_create('Genesys', 'Altro', null, 'Snake-Eye', null, 'run-test-0004')$q$);
  if e is null then raise exception 'R1 FALLITO: formato non valido accettato'; end if;
  insert into t_log (msg) values ('OK R1 — tornei solo di oggi, niente doppioni, limite giornaliero, iscrizione automatica in classifica');
end $$;

-- R2: le partite RUN muovono solo l'Elo di chi le registra
do $$ declare t uuid; m jsonb; c0 integer := 1000; a0 integer; b0 integer; e text; begin
  select id into t from public.run_tournaments where user_id = pg_temp.uid('Carla') and format = 'Advanced';
  a0 := pg_temp.elo('Anna'); b0 := pg_temp.elo('Bruno');
  perform pg_temp.as_('Carla');
  m := public.run_match_add(t, null, null, 'Marco Rossi', 'Yubel', true, '2-1', 'giocato bene il side', 'run-m-0001');
  if (m->>'result') <> 'win' or (m->>'elo_delta')::integer <> 10 or (m->>'opp_elo')::integer <> 1000 or m ? 'notes' then raise exception 'R2 FALLITO: vittoria su non iscritto %', m; end if;
  if (m->>'my_deck') <> 'Snake-Eye' then raise exception 'R2 FALLITO: deck del torneo non usato'; end if;
  m := public.run_match_add(t, 'Snake-Eye', pg_temp.uid('Anna'), null, 'Tenpai', false, '0-2', null, 'run-m-0002');
  if (m->>'result') <> 'loss' or (m->>'opp_name') <> 'Anna' or (m->>'opp_elo')::integer <> a0 then raise exception 'R2 FALLITO: sconfitta con iscritta %', m; end if;
  m := public.run_match_add(t, null, pg_temp.uid('Bruno'), null, 'Labrynth', null, '1-1', null, 'run-m-0003');
  if pg_temp.elo('Anna') <> a0 or pg_temp.elo('Bruno') <> b0 then raise exception 'R2 FALLITO: l''Elo degli avversari è cambiato'; end if;
  if pg_temp.elo('Carla') <> (select 1000 + sum(elo_delta) from public.run_matches where user_id = pg_temp.uid('Carla') and status = 'active') then raise exception 'R2 FALLITO: Elo di Carla %', pg_temp.elo('Carla'); end if;
  if (select run_wins || '/' || run_draws || '/' || run_losses || '/' || run_tournaments from public.ladder_rank_standings_v where user_id = pg_temp.uid('Carla') and format = 'Advanced') <> '1/1/1/1'
    then raise exception 'R2 FALLITO: statistiche RUN'; end if;
  if (select wins + draws + losses from public.ladder_ratings where user_id = pg_temp.uid('Carla') and format = 'Advanced') <> 0 then raise exception 'R2 FALLITO: la RUN conta nelle sfide'; end if;
  if not exists (select 1 from public.notifications where user_id = pg_temp.uid('Anna') and kind = 'ladder_run_vs') then raise exception 'R2 FALLITO: Anna non è stata avvisata'; end if;
  e := pg_temp.err(format('select public.run_match_add(%L, null, %L, null, %L, null, %L, null, %L)', t, pg_temp.uid('Carla'), 'Yubel', '2-0', 'run-m-0004'));
  if e is null then raise exception 'R2 FALLITO: partita contro sé stessa accettata'; end if;
  e := pg_temp.err(format('select public.run_match_add(%L, null, null, %L, %L, null, %L, null, %L)', t, 'Pippo', 'Yubel', '3-0', 'run-m-0005'));
  if e is null then raise exception 'R2 FALLITO: punteggio 3-0 accettato'; end if;
  perform pg_temp.as_('Bruno');
  e := pg_temp.err(format('select public.run_match_add(%L, null, null, %L, %L, null, %L, null, %L)', t, 'Pippo', 'Yubel', '2-0', 'run-m-0006'));
  if e is null or e not like '%non trovato%' then raise exception 'R2 FALLITO: partita nel torneo di un altro (%)', e; end if;
  insert into t_log (msg) values ('OK R2 — la RUN muove solo l''Elo di chi registra; avversario iscritto avvisato; controlli sui dati');
end $$;

-- R3: note private, partite pubbliche senza note, tornei chiusi il giorno dopo
do $$ declare n integer; e text; t uuid; begin
  set local role authenticated;
  perform pg_temp.as_('Anna');
  select count(*) into n from public.run_matches; if n <> 0 then raise exception 'R3 FALLITO: Anna legge le partite di Carla con le note'; end if;
  select count(*) into n from public.run_matches_v where user_id = pg_temp.uid('Carla'); if n <> 3 then raise exception 'R3 FALLITO: vista pubblica %', n; end if;
  select count(*) into n from public.run_tournaments; if n <> 2 then raise exception 'R3 FALLITO: tornei visibili %', n; end if;
  e := pg_temp.err($q$insert into public.run_tournaments (user_id, format, store, deck, played_on, client_request_id) values (auth.uid(), 'Advanced', 'X', 'Y', current_date - 3, 'hack-0001')$q$);
  if e is null then raise exception 'R3 FALLITO: inserimento diretto con data passata'; end if;
  perform pg_temp.as_('Carla');
  select count(*) into n from public.run_matches where notes is not null; if n <> 1 then raise exception 'R3 FALLITO: Carla non vede le sue note'; end if;
  reset role;
  select id into t from public.run_tournaments where user_id = pg_temp.uid('Carla') and format = 'Edison';
  update public.run_tournaments set played_on = played_on - 2 where id = t;
  perform pg_temp.as_('Carla');
  e := pg_temp.err(format('select public.run_match_add(%L, null, null, %L, %L, null, %L, null, %L)', t, 'Pippo', 'Yubel', '2-0', 'run-m-0007'));
  if e is null or e not like '%chiuso%' then raise exception 'R3 FALLITO: torneo vecchio ancora aperto (%)', e; end if;
  insert into t_log (msg) values ('OK R3 — note private, partite visibili a tutti senza note, niente scritture dirette, torneo chiuso il giorno dopo');
end $$;

-- R4: segnalazioni e annullamento dello staff con ricalcolo dell'Elo
do $$ declare t uuid; m uuid; r uuid; e text; c0 integer; begin
  select id into t from public.run_tournaments where user_id = pg_temp.uid('Carla') and format = 'Advanced';
  select id into m from public.run_matches where tournament_id = t and round = 1;
  perform pg_temp.as_('Carla'); e := pg_temp.err(format('select public.run_report(%L, null, %L)', t, 'segnalo me stessa'));
  if e is null then raise exception 'R4 FALLITO: autosegnalazione'; end if;
  perform pg_temp.as_('Bruno'); r := public.run_report(null, m, 'Marco Rossi non era al torneo');
  e := pg_temp.err(format('select public.run_report(null, %L, %L)', m, 'ancora una volta'));
  if e is null or e not like '%già segnalato%' then raise exception 'R4 FALLITO: doppia segnalazione (%)', e; end if;
  if not exists (select 1 from public.notifications where user_id = pg_temp.uid('Admin') and kind = 'ladder_run_report') then raise exception 'R4 FALLITO: staff non avvisato'; end if;
  e := pg_temp.err(format('select public.admin_run_annul(null, %L, %L)', m, 'prova senza permessi'));
  if e is null or e not like '%Permessi%' then raise exception 'R4 FALLITO: un giocatore annulla (%)', e; end if;
  perform pg_temp.as_('Admin'); perform public.admin_run_annul(null, m, 'avversario inesistente');
  if (select status from public.run_reports where id = r) <> 'upheld' then raise exception 'R4 FALLITO: segnalazione non chiusa'; end if;
  c0 := pg_temp.elo('Carla');
  if c0 <> (select 1000 + sum(elo_delta) from public.run_matches where user_id = pg_temp.uid('Carla') and status = 'active' and format = 'Advanced') then raise exception 'R4 FALLITO: Elo dopo annullo %', c0; end if;
  if (select run_wins from public.ladder_ratings where user_id = pg_temp.uid('Carla') and format = 'Advanced') <> 0 then raise exception 'R4 FALLITO: vittoria RUN rimasta'; end if;
  if not exists (select 1 from public.notifications where user_id = pg_temp.uid('Carla') and kind = 'ladder_run_annul') then raise exception 'R4 FALLITO: Carla non avvisata'; end if;
  perform public.admin_run_annul(t, null, 'torneo inventato');
  if pg_temp.elo('Carla') <> 1000 or (select status from public.run_tournaments where id = t) <> 'annulled' then raise exception 'R4 FALLITO: annullo torneo'; end if;
  if (select run_tournaments from public.ladder_rank_standings_v where user_id = pg_temp.uid('Carla') and format = 'Advanced') <> 0 then raise exception 'R4 FALLITO: torneo annullato ancora contato'; end if;
  insert into t_log (msg) values ('OK R4 — segnalazioni (una a testa, non le proprie), solo lo staff annulla, Elo ricalcolato');
end $$;

-- R5: togliere una propria partita sbagliata; piazzamento; nuova stagione azzera la RUN
do $$ declare t jsonb; m jsonb; r jsonb; s jsonb; begin
  perform pg_temp.as_('Anna');
  t := public.run_tournament_create('Advanced', 'Games Academy', null, 'Tenpai', null, 'run-test-0010');
  m := public.run_match_add((t->>'id')::uuid, null, null, 'Luca', 'Yubel', true, '2-0', null, 'run-m-0010');
  r := public.run_match_remove((m->>'id')::uuid);
  if (select status from public.run_matches where id = (m->>'id')::uuid) <> 'removed' then raise exception 'R5 FALLITO: partita non tolta'; end if;
  if exists (select 1 from public.run_matches_v where id = (m->>'id')::uuid) then raise exception 'R5 FALLITO: partita tolta ancora visibile'; end if;
  t := public.run_tournament_update((t->>'id')::uuid, 24, 1);
  if (t->>'placement')::integer <> 1 or (t->>'players')::integer <> 24 then raise exception 'R5 FALLITO: piazzamento'; end if;
  perform public.run_match_add((t->>'id')::uuid, null, null, 'Luca', 'Yubel', true, '2-0', null, 'run-m-0011');
  delete from public.notifications;
  -- nello stesso test il tempo non passa: si spostano indietro le partite come se fossero di ieri
  update public.run_tournaments set created_at = created_at - interval '1 day'; update public.run_matches set created_at = created_at - interval '1 day';
  perform set_config('app.ladder_correct', 'on', true); update public.ladder_matches set closed_at = closed_at - interval '1 day' where closed_at is not null; perform set_config('app.ladder_correct', '', true);
  perform pg_temp.as_('Admin'); s := public.admin_ladder_new_season('Seconda', 'test della RUN');
  if exists (select 1 from public.ladder_ratings where elo <> 1000 or run_wins + run_draws + run_losses <> 0 or peak_elo <> 1000) then raise exception 'R5 FALLITO: azzeramento'; end if;
  if exists (select 1 from public.notifications where kind = 'ladder_rank') then raise exception 'R5 FALLITO: notifiche di rango all''azzeramento'; end if;
  if exists (select 1 from public.ladder_rank_standings_v where run_tournaments <> 0) then raise exception 'R5 FALLITO: tornei vecchi contati'; end if;
  perform public._ladder_rebuild('Advanced');
  if pg_temp.elo('Anna') <> 1000 then raise exception 'R5 FALLITO: il ricalcolo riporta partite della stagione vecchia'; end if;
  insert into t_log (msg) values ('OK R5 — correzione delle proprie partite, piazzamento, nuova stagione azzera anche la RUN');
end $$;

select msg from t_log order by n;
rollback;
