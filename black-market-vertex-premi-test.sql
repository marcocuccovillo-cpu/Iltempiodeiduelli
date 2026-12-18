-- =====================================================================
-- TEST DELLA MIGRAZIONE 069 (premi VERTEX). SOLO su un database di PROVA vuoto, DOPO tutte le migrazioni fino alla 069.
-- Finisce con ROLLBACK: non lascia dati. Se un controllo fallisce compare un errore con il nome dello scenario.
-- =====================================================================
begin;
do $$ begin
  if exists (select 1 from public.profiles) then
    raise exception 'TEST NON ESEGUITO: questo database contiene già dati. Eseguilo solo su un database di prova vuoto. Non è stato modificato nulla.';
  end if;
end $$;
create temp table t_log (n serial, msg text);
create function pg_temp.uid(n text) returns uuid language sql immutable as $$ select md5('tempio-vx-' || n)::uuid $$;
create function pg_temp.as_(n text) returns text language sql as $$ select set_config('request.jwt.claims', json_build_object('sub', pg_temp.uid(n), 'role', 'authenticated')::text, true) $$;
create function pg_temp.err(q text) returns text language plpgsql as $$ begin execute q; return null; exception when others then return sqlerrm; end $$;
create function pg_temp.has(n text, k text) returns boolean language sql as $$ select exists (select 1 from public.vx_awards where user_id = pg_temp.uid(n) and badge_key = k) $$;
create function pg_temp.bal(n text) returns integer language sql as $$ select balance from public.wallets where user_id = pg_temp.uid(n) $$;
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
  perform pg_temp.as_('Admin');
  perform public.admin_set_setting('ladder_max_pair_per_day', 50, 'test dei premi');
  perform public.admin_set_setting('season_min_matches', 1, 'test dei premi');
end $$;

-- B1: badge RUN che si sbloccano da soli
do $$ declare t jsonb; i integer; begin
  perform pg_temp.as_('Carla');
  t := public.run_tournament_create('Advanced', 'Games Academy', null, 'Snake-Eye', null, 'vx-t-0001');
  if not pg_temp.has('Carla', 'run_first') then raise exception 'B1 FALLITO: manca Primo Torneo'; end if;
  for i in 1..5 loop perform public.run_match_add((t->>'id')::uuid, null, null, 'Avversario ' || i, 'Yubel', i % 2 = 0, '2-0', null, 'vx-m-000' || i); end loop;
  if not (pg_temp.has('Carla', 'undefeated') and pg_temp.has('Carla', 'perfect') and pg_temp.has('Carla', 'streak_5')) then raise exception 'B1 FALLITO: Imbattuto, Perfezione o In Fiamme mancanti'; end if;
  if pg_temp.has('Carla', 'store_king') then raise exception 'B1 FALLITO: Re del Negozio senza piazzamento'; end if;
  perform public.run_tournament_update((t->>'id')::uuid, 12, 1);
  if not (pg_temp.has('Carla', 'store_king') and pg_temp.has('Carla', 'top4')) then raise exception 'B1 FALLITO: piazzamento non premiato'; end if;
  if not exists (select 1 from public.notifications where user_id = pg_temp.uid('Carla') and kind = 'ladder_badge') then raise exception 'B1 FALLITO: nessuna notifica di badge'; end if;
  update public.ladder_ratings set elo = 1150 where user_id = pg_temp.uid('Carla') and format = 'Advanced';   -- come dopo tante vittorie
  perform public._vx_check(pg_temp.uid('Carla'));
  if not (pg_temp.has('Carla', 'rank_2')) or pg_temp.has('Carla', 'rank_3') then raise exception 'B1 FALLITO: rango Paladino della stagione (Elo %)', (select elo from public.ladder_ratings where user_id = pg_temp.uid('Carla')); end if;
  if (select season from public.vx_awards where user_id = pg_temp.uid('Carla') and badge_key = 'rank_2') <> public._vx_season() then raise exception 'B1 FALLITO: stagione del badge'; end if;
  insert into t_log (msg) values ('OK B1 — badge RUN (primo torneo, imbattuto, perfezione, serie, piazzamento) e di rango, con notifica');
end $$;

-- B2: vetrina con titolo e cornice
do $$ declare a uuid; o uuid; e text; s jsonb; begin
  select id into a from public.vx_awards where user_id = pg_temp.uid('Carla') and badge_key = 'perfect';
  select id into o from public.vx_awards where user_id = pg_temp.uid('Carla') and badge_key = 'store_king';
  perform pg_temp.as_('Carla'); s := public.vx_set_showcase(a, o);
  if s->>'title' <> 'Perfezione' or s->>'frame_tier' <> 'gold' then raise exception 'B2 FALLITO: vetrina %', s; end if;
  perform pg_temp.as_('Anna'); e := pg_temp.err(format('select public.vx_set_showcase(%L, null)', a));
  if e is null or e not like '%Non hai%' then raise exception 'B2 FALLITO: badge altrui in vetrina (%)', e; end if;
  insert into t_log (msg) values ('OK B2 — titolo e cornice solo con badge propri');
end $$;

-- O1: obiettivi stagionali e riscossione dei BC
do $$ declare id uuid; l jsonb; e text; b0 integer; r jsonb; begin
  perform pg_temp.as_('Anna'); e := pg_temp.err($q$select public.admin_vx_objective_save(null, 'Prova', null, 'run_wins', 1, null, 100, null, true, 0, 'test dei premi')$q$);
  if e is null or e not like '%Permessi%' then raise exception 'O1 FALLITO: un giocatore crea obiettivi'; end if;
  update public.vx_objectives set active = false;
  perform pg_temp.as_('Admin');
  id := public.admin_vx_objective_save(null, 'Vinci 3 partite RUN', null, 'run_wins', 3, null, 300, null, true, 1, 'test dei premi');
  perform public.admin_vx_objective_save(null, 'Gioca 2 tornei', null, 'run_tournaments', 2, null, 200, null, true, 2, 'test dei premi');
  perform pg_temp.as_('Carla'); l := public.vx_objectives_mine();
  if jsonb_array_length(l) <> 2 or (l->0->>'progress')::integer <> 5 or (l->1->>'progress')::integer <> 1 then raise exception 'O1 FALLITO: progressi %', l; end if;
  e := pg_temp.err(format('select public.vx_objective_claim(%L)', (l->1->>'id')));
  if e is null or e not like '%non ancora completato%' then raise exception 'O1 FALLITO: riscosso un obiettivo incompleto (%)', e; end if;
  b0 := pg_temp.bal('Carla'); r := public.vx_objective_claim(id);
  if pg_temp.bal('Carla') <> b0 + 300 or (r->>'all_done')::boolean then raise exception 'O1 FALLITO: pagamento %', r; end if;
  if not exists (select 1 from public.ledger_entries where user_id = pg_temp.uid('Carla') and kind = 'vx_reward' and amount = 300) then raise exception 'O1 FALLITO: registro contabile'; end if;
  e := pg_temp.err(format('select public.vx_objective_claim(%L)', id));
  if e is null or e not like '%già riscosso%' then raise exception 'O1 FALLITO: doppia riscossione'; end if;
  perform public.run_tournament_create('Edison', 'Fumetteria', null, 'Blue-Eyes', null, 'vx-t-0002');
  if not exists (select 1 from public.notifications where user_id = pg_temp.uid('Carla') and kind = 'ladder_objective') then raise exception 'O1 FALLITO: avviso di obiettivo completato'; end if;
  r := public.vx_objective_claim((l->1->>'id')::uuid);
  if not (r->>'all_done')::boolean or not pg_temp.has('Carla', 'obj_all') then raise exception 'O1 FALLITO: Completista'; end if;
  insert into t_log (msg) values ('OK O1 — obiettivi creati dallo staff, progressi, BC una volta sola, avviso e badge Completista');
end $$;

-- S1: fine stagione con Albo d'oro, BC e badge; Pioniere per la prima stagione
do $$ declare a0 integer; b0 integer; s jsonb; h integer; e text; begin
  perform pg_temp.play('Anna', 'Bruno', 'a'); perform pg_temp.play('Anna', 'Bruno', 'a');
  a0 := pg_temp.bal('Anna'); b0 := pg_temp.bal('Bruno');
  delete from public.notifications;
  perform pg_temp.as_('Admin'); s := public.admin_ladder_new_season('Ascesa', 'test dei premi');
  select count(*) into h from public.vx_hall where season = 1 and format = 'Advanced';
  if h <> 3 then raise exception 'S1 FALLITO: Albo d''oro Advanced con % duellanti', h; end if;
  if (select user_id from public.vx_hall where season = 1 and format = 'Advanced' and position = 1) <> pg_temp.uid('Carla') then raise exception 'S1 FALLITO: primo posto'; end if;
  if pg_temp.bal('Anna') <> a0 + 3000 or pg_temp.bal('Bruno') <> b0 + 2000 then raise exception 'S1 FALLITO: premi in BC %/%', pg_temp.bal('Anna') - a0, pg_temp.bal('Bruno') - b0; end if;
  if not (pg_temp.has('Carla', 'season_1') and pg_temp.has('Anna', 'season_3') and pg_temp.has('Bruno', 'season_3')) then raise exception 'S1 FALLITO: badge di fine stagione'; end if;
  if not (pg_temp.has('Anna', 'pioneer') and pg_temp.has('Carla', 'pioneer')) or pg_temp.has('Admin', 'pioneer') then raise exception 'S1 FALLITO: Pioniere'; end if;
  if not exists (select 1 from public.notifications where user_id = pg_temp.uid('Bruno') and kind = 'ladder_season') then raise exception 'S1 FALLITO: notifica di fine stagione'; end if;
  if exists (select 1 from public.notifications where kind = 'ladder_rank') then raise exception 'S1 FALLITO: notifiche di rango all''azzeramento'; end if;
  if (select label from public.vx_awards_v where user_id = pg_temp.uid('Carla') and badge_key = 'season_1') <> 'Campione · Genesi Advanced' then
    raise exception 'S1 FALLITO: etichetta %', (select label from public.vx_awards_v where user_id = pg_temp.uid('Carla') and badge_key = 'season_1'); end if;
  if (s->'hall'->>'season')::integer <> 1 or (select count(*) from public.vx_hall_v where season = 1) < 3 then raise exception 'S1 FALLITO: risposta %', s; end if;
  if (public._vx_season_close()->>'skipped') is null and exists (select 1 from public.vx_hall where season = 2) then raise exception 'S1 FALLITO: stagione chiusa due volte'; end if;
  insert into t_log (msg) values ('OK S1 — fine stagione: Albo d''oro, BC ai primi, badge Campione/Podio, Pioniere, nessun rumore di notifiche');
end $$;

-- P1: premi fisici, badge speciali, record
do $$ declare p uuid; e text; a uuid; r jsonb; n integer; begin
  perform pg_temp.as_('Anna'); e := pg_temp.err($q$select public.admin_vx_prize_save(null, 'Box di buste', null, '📦', 'top', null, 0, true, 'test dei premi')$q$);
  if e is null or e not like '%Permessi%' then raise exception 'P1 FALLITO: un giocatore pubblica premi'; end if;
  perform pg_temp.as_('Admin');
  p := public.admin_vx_prize_save(null, 'Box di buste per il 1º Advanced', 'Una box sigillata dell''ultima espansione', '📦', 'top', 2, 1, true, 'test dei premi');
  perform public.admin_vx_prize_winner(p, pg_temp.uid('Anna'), 'consegna al Tempio', false, 'test dei premi');
  if not exists (select 1 from public.notifications where user_id = pg_temp.uid('Anna') and kind = 'ladder_prize') then raise exception 'P1 FALLITO: vincitore non avvisato'; end if;
  perform public.admin_vx_prize_winner(p, pg_temp.uid('Anna'), 'consegnato', true, 'test dei premi');
  if (select delivered_at from public.vx_prizes where id = p) is null then raise exception 'P1 FALLITO: consegna'; end if;
  e := pg_temp.err(format('select public.admin_vx_award(%L, %L, %L)', pg_temp.uid('Bruno'), 'perfect', 'test dei premi'));
  if e is null or e not like '%non si assegna%' then raise exception 'P1 FALLITO: badge automatico assegnato a mano'; end if;
  a := public.admin_vx_award(pg_temp.uid('Bruno'), 'staff_star', 'aiuto ai tornei');
  if not pg_temp.has('Bruno', 'staff_star') then raise exception 'P1 FALLITO: badge speciale'; end if;
  perform public.admin_vx_award_revoke(a, 'assegnato per errore');
  if pg_temp.has('Bruno', 'staff_star') then raise exception 'P1 FALLITO: revoca'; end if;
  r := public.vx_records();
  select count(*) into n from jsonb_array_elements(r) x where x->>'key' in ('peak','titles','tournaments','run_wins','streak','stores','duels','badges');
  if n < 8 then raise exception 'P1 FALLITO: record %', r; end if;
  if (select (x->>'value')::integer from jsonb_array_elements(r) x where x->>'key' = 'streak') <> 5 then raise exception 'P1 FALLITO: serie record'; end if;
  set local role authenticated; perform pg_temp.as_('Bruno');
  select count(*) into n from public.vx_objective_claims; if n <> 0 then raise exception 'P1 FALLITO: Bruno legge le riscossioni altrui'; end if;
  select count(*) into n from public.vx_showcase_v where user_id = pg_temp.uid('Carla') and title = 'Perfezione'; if n <> 1 then raise exception 'P1 FALLITO: vetrina pubblica'; end if;
  e := pg_temp.err($q$insert into public.vx_awards (user_id, badge_key) values (auth.uid(), 'run_100')$q$);
  if e is null then raise exception 'P1 FALLITO: badge scritto a mano dal browser'; end if;
  reset role;
  insert into t_log (msg) values ('OK P1 — premi fisici con vincitore e consegna, badge speciali e revoca, record, permessi di lettura');
end $$;

select msg from t_log order by n;
rollback;
