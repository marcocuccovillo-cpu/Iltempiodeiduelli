-- =====================================================================
-- TEST DELLA MIGRAZIONE 060 (Avventura: Palude delle Lanterne). SOLO su un database di PROVA vuoto, DOPO la 059 e la 060.
-- Finisce con ROLLBACK: non lascia dati.
-- =====================================================================
begin;
do $$ begin
  if exists (select 1 from public.profiles) then
    raise exception 'TEST NON ESEGUITO: questo database contiene già dati. Eseguilo solo su un database di prova vuoto. Non è stato modificato nulla.';
  end if;
end $$;
create temp table t_log (n serial, msg text);
create function pg_temp.uid(n text) returns uuid language sql immutable as $$ select md5('tempio-palude-' || n)::uuid $$;
create function pg_temp.as_(n text) returns text language sql as $$ select set_config('request.jwt.claims', json_build_object('sub', pg_temp.uid(n), 'role', 'authenticated')::text, true) $$;
create function pg_temp.err(q text) returns text language plpgsql as $$ begin execute q; return null; exception when others then return sqlerrm; end $$;
create function pg_temp.win(p_foe text) returns jsonb language plpgsql as $$
declare b jsonb; r jsonb; i integer := 0;
begin
  b := public.adv_battle_start(p_foe);
  loop i := i + 1; r := public.adv_battle_act((b->>'id')::uuid, 'atk'); exit when r->>'result' is not null or i > 80; end loop;
  return r;
end $$;
do $$ declare n text; begin
  foreach n in array array['Admin','Eroe','Vet'] loop
    insert into auth.users (id, email, aud, role) values (pg_temp.uid(n), lower(n) || '@test.local', 'authenticated', 'authenticated');
    perform pg_temp.as_(n); perform public.register_profile(n);
  end loop;
end $$;
do $$
declare s jsonb; r jsonb; k integer; me uuid := pg_temp.uid('Eroe'); curse boolean := false; b jsonb;
begin
  perform pg_temp.as_('Eroe'); perform public.adv_state();
  -- P1: la Palude si apre solo dopo il Capitolo 1
  assert pg_temp.err('select public.adv_travel(''palude'')') like '%ancora chiusa%', 'P1: Porta chiusa';
  perform public._adv_set(me, 'valle.main', 5);
  r := public.adv_travel('palude');
  assert (r->>'first')::boolean and r->'state'->'hero'->>'region' = 'palude' and (r->'state'->'hero'->>'y')::numeric = 31, format('P1: arrivo (%s)', r->'state'->'hero');
  assert not (public.adv_travel('palude')->>'first')::boolean, 'P1: il primo arrivo si riconosce una volta';
  insert into t_log (msg) values ('OK P1 — la Palude si raggiunge solo con la Porta del Tempio aperta');
  -- P2: ogni regione ha i suoi nemici
  assert pg_temp.err('select public.adv_battle_start(''slime'')') like '%non vive nella Palude%', 'P2: niente melme in Palude';
  assert pg_temp.err('select public.adv_battle_start(''witch'')') like '%vuota%', 'P2: la Strega non c''è ancora';
  assert pg_temp.err('select public.adv_event(''talk'', ''orfeo'')') like '%non valido%', 'P2: Orfeo è nella Valle';
  insert into t_log (msg) values ('OK P2 — ogni regione ha i suoi nemici e i suoi personaggi');
  -- P3: il Capitolo 2 nell'ordine giusto
  update public.adv_heroes set level = 40 where user_id = me; perform public.adv_event('well');
  assert pg_temp.err('select public.adv_event(''lamp'', ''0'')') like '%Borgo%', 'P3: lanterne dopo Ilde';
  r := public.adv_event('talk', 'ilde'); assert r->>'msg' = 'pquest:1', 'P3: Ilde';
  for k in 0..4 loop r := public.adv_event('lamp', k::text); end loop;
  assert r->>'msg' = 'pquest:2' and public._adv_get(me, 'palude.main') = 2, 'P3: cinque lanterne';
  assert pg_temp.err('select public.adv_event(''lamp'', ''2'')') like '%già accesa%', 'P3: una lanterna si accende una volta';
  for k in 1..3 loop r := pg_temp.win('will'); assert r->>'result' = 'won', format('P3: fuoco fatuo %s', k); end loop;
  assert (r->'gain'->>'quest')::int = 3 and public._adv_get(me, 'palude.shards') = 3, format('P3: tre frammenti (%s)', r->'gain');
  b := public.adv_battle_start('witch');
  update public.adv_heroes set level = 1 where user_id = me;                                -- per vedere la maledizione serve una battaglia lunga
  for k in 1..4 loop r := public.adv_battle_act((b->>'id')::uuid, 'atk'); if r->'events' @> '[{"k":"curse"}]' then curse := true; end if; exit when r->>'result' is not null; end loop;
  update public.adv_heroes set level = 40 where user_id = me; perform public.adv_event('well');
  assert curse, 'P3: la Strega lancia la maledizione al terzo turno';
  r := pg_temp.win('witch'); assert r->>'result' = 'won' and (r->'gain'->>'quest')::int = 4, format('P3: Strega (%s)', r);
  r := public.adv_event('talk', 'ilde'); assert r->>'msg' = 'pquest:5' and (r->'gain'->>'bc')::int = 150 and r->'state'->'hero'->>'title' = 'Lanterna della Palude', format('P3: fine (%s)', r->'gain');
  insert into t_log (msg) values ('OK P3 — Capitolo 2 completo: Ilde, 5 lanterne, 3 frammenti, la Strega e la sua maledizione, il ritorno');
  -- P4: la rete di Bruno
  assert pg_temp.err('select public.adv_event(''net'')') like '%vecchia rete%', 'P4: rete prima di Bruno';
  perform public.adv_event('talk', 'bruno'); perform public.adv_event('net'); r := public.adv_event('talk', 'bruno');
  assert r->>'msg' = 'bruno:3' and (r->'gain'->>'bc')::int = 40, 'P4: rete restituita';
  insert into t_log (msg) values ('OK P4 — missione di Bruno');
  -- P5: chi sviene in Palude torna al Borgo; si torna nella Valle
  update public.adv_heroes set level = 1, hp = 1, pos_x = 30, pos_y = 5 where user_id = me;
  b := public.adv_battle_start('toad'); k := 0;
  loop k := k + 1; r := public.adv_battle_act((b->>'id')::uuid, 'atk'); exit when r->>'result' is not null or k > 30; update public.adv_heroes set hp = 1 where user_id = me; end loop;
  if r->>'result' = 'lost' then s := public.adv_state(); assert (s->'hero'->>'x')::numeric = 23 and (s->'hero'->>'y')::numeric = 27, 'P5: rinasce al Borgo';
    insert into t_log (msg) values ('OK P5 — chi sviene nella Palude torna al Borgo delle Palafitte');
  else insert into t_log (msg) values ('-- P5: il rospo è stato sconfitto prima (esito casuale), prova non conclusiva'); end if;
  r := public.adv_travel('valle'); assert r->'state'->'hero'->>'region' = 'valle' and (r->'state'->'hero'->>'y')::numeric = 3, 'P5: ritorno alla Porta';
  -- P6: sprite dei compagni
  perform pg_temp.as_('Vet');
  if to_regclass('public.game_heroes') is not null then
    insert into public.game_heroes (user_id, level) values (pg_temp.uid('Vet'), 50) on conflict (user_id) do update set level = 50;
    insert into public.game_hero_pets (user_id, pet_id, level, active) values (pg_temp.uid('Vet'), 'pet_volpe', 30, true) on conflict do nothing;
    s := public.adv_state();
    assert s->'allies'->0->>'sprite' = 'volpe' and (s->'allies'->0->>'tier')::int = 2 and s->'hero'->'ally'->>'sprite' = 'volpe', format('P6: sprite (%s)', s->'allies');
    insert into t_log (msg) values ('OK P6 — l''alleato porta lo sprite e il grado del suo compagno dello Stagno');
  else insert into t_log (msg) values ('-- P6 saltato: lo Stagno non è installato'); end if;
end $$;
select msg as risultato from t_log order by n;
rollback;
