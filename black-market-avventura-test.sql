-- =====================================================================
-- TEST DELLA MIGRAZIONE 059 (Avventura). SOLO su un database di PROVA vuoto, DOPO la 059. Finisce con ROLLBACK: non lascia dati.
-- =====================================================================
begin;
do $$ begin
  if exists (select 1 from public.profiles) then
    raise exception 'TEST NON ESEGUITO: questo database contiene già dati. Eseguilo solo su un database di prova vuoto. Non è stato modificato nulla.';
  end if;
end $$;
create temp table t_log (n serial, msg text);
create function pg_temp.uid(n text) returns uuid language sql immutable as $$ select md5('tempio-avventura-' || n)::uuid $$;
create function pg_temp.as_(n text) returns text language sql as $$ select set_config('request.jwt.claims', json_build_object('sub', pg_temp.uid(n), 'role', 'authenticated')::text, true) $$;
create function pg_temp.err(q text) returns text language plpgsql as $$ begin execute q; return null; exception when others then return sqlerrm; end $$;
create function pg_temp.err_as(n text, q text) returns text language plpgsql as $$ begin perform pg_temp.as_(n); return pg_temp.err(q); end $$;
-- vince una battaglia contro p_foe (eroe reso forte apposta); restituisce l'ultimo esito
create function pg_temp.win(p_foe text) returns jsonb language plpgsql as $$
declare b jsonb; r jsonb; i integer := 0;
begin
  b := public.adv_battle_start(p_foe);
  loop i := i + 1; r := public.adv_battle_act((b->>'id')::uuid, 'atk'); exit when r->>'result' is not null or i > 60; end loop;
  return r;
end $$;
create function pg_temp.bal(n text) returns integer language sql as $$ select balance from public.wallets where user_id = pg_temp.uid(n) $$;

do $$ declare n text; begin
  foreach n in array array['Admin','Nuova','Vet','Altro'] loop
    insert into auth.users (id, email, aud, role) values (pg_temp.uid(n), lower(n) || '@test.local', 'authenticated', 'authenticated');
    perform pg_temp.as_(n); perform public.register_profile(n);
  end loop;
end $$;

do $$
declare s jsonb; r jsonb; b jsonb; e text; k integer; bal0 integer; vet uuid := pg_temp.uid('Vet');
begin
  -- A1: giocatrice nuova
  perform pg_temp.as_('Nuova'); s := public.adv_state();
  assert (s->'hero'->>'level')::int = 1 and (s->'hero'->>'potions')::int = 2 and s->'converted' = 'null'::jsonb, format('A1: %s', s->'hero');
  assert (select count(*) from jsonb_array_elements(s->'items') x where (x->>'equipped')::boolean) = 2, 'A1: spada e tunica indossate';
  assert (s->'hero'->>'hp')::int = (s->'hero'->>'max_hp')::int, 'A1: vita piena';
  insert into t_log (msg) values (format('OK A1 — eroe nuovo: livello 1, %s PV, attacco %s, 2 pozioni', s->'hero'->>'max_hp', s->'hero'->>'atk'));

  -- A2: veterano della Guerra degli Eroi
  perform pg_temp.as_('Vet');
  if to_regclass('public.game_heroes') is not null then
    insert into public.game_heroes (user_id, level, bosses_beaten) values (vet, 300, 2) on conflict (user_id) do update set level = 300, bosses_beaten = 2;
    insert into public.game_inventory (user_id, item_id, source) select vet, id, 'shop' from public.game_items where rarity in ('epico','mitico') order by id limit 12 on conflict do nothing;
    insert into public.game_hero_pets (user_id, pet_id, level, active) values (vet, 'pet_ranocchio', 45, false), (vet, 'pet_tartaruga', 12, true) on conflict do nothing;
    insert into public.game_tower (user_id, best_floor, record_floor) values (vet, 1049, 1050) on conflict (user_id) do update set best_floor = 1049, record_floor = 1050;
    insert into public.game_dungeon_progress (user_id, dungeon_no, clears) select vet, no, 1 from public.game_dungeons order by no limit 6 on conflict do nothing;
    s := public.adv_state();
    assert (s->'hero'->>'level')::int = 5, format('A2: livello 5 (%s)', s->'hero'->>'level');
    assert (s->'converted'->>'old_level')::int = 300 and (s->'converted'->>'gear')::boolean, format('A2: conversione (%s)', s->'converted');
    assert exists (select 1 from jsonb_array_elements(s->'items') x where x->>'id' = 'spada_ferro' and (x->>'equipped')::boolean), 'A2: spada di ferro indossata';
    assert exists (select 1 from jsonb_array_elements(s->'items') x where x->>'id' = 'amuleto_lucciola'), 'A2: amuleto della lucciola (aveva un mitico)';
    assert (s->'hero'->>'potions')::int = 2, format('A2: pozioni (%s)', s->'hero'->>'potions');
    assert jsonb_array_length(s->'allies') = 2 and (s->'allies'->0->>'active')::boolean and s->'allies'->0->>'name' = 'Tartaruga Muschio' and (s->'hero'->'ally'->>'level')::int = 1, format('A2: alleati (%s)', s->'allies');
    assert jsonb_array_length(s->'looks') = 5 and s->'look'->>'cape' = 'mantello_veterano' and (s->'look'->>'aura')::boolean and (s->'look'->>'crown')::boolean, format('A2: aspetto (%s / %s)', s->'look', s->'looks');
    assert s->'hero'->>'title' like 'Scalatore della Torre · piano 1050%' and jsonb_array_length(s->'titles') = 4, format('A2: titoli (%s / %s)', s->'hero'->>'title', s->'titles');
    s := public.adv_state();
    assert (select count(*) from public.adv_heroes where user_id = vet) = 1 and (s->'hero'->>'level')::int = 5, 'A2: la conversione avviene una volta sola';
    assert (select level from public.game_heroes where user_id = vet) = 300, 'A2: i dati vecchi restano';
    insert into t_log (msg) values (format('OK A2 — veterano livello 300 → livello 5, %s PV, attacco %s (eroe nuovo: 70 / 12), alleato %s, %s ornamenti, titolo «%s»',
      s->'hero'->>'max_hp', s->'hero'->>'atk', s->'hero'->'ally'->>'name', jsonb_array_length(s->'looks'), s->'hero'->>'title'));
  else insert into t_log (msg) values ('-- A2 saltato: la Guerra degli Eroi non è installata');
  end if;

  -- A3: il Capitolo 1 nell'ordine giusto (eroe reso forte per vincere sempre)
  perform pg_temp.as_('Nuova'); update public.adv_heroes set level = 30 where user_id = pg_temp.uid('Nuova'); perform public.adv_event('well');
  assert pg_temp.err('select public.adv_event(''chest'')') like '%sigillato%', 'A3: niente scorciatoie verso lo scrigno';
  assert pg_temp.err('select public.adv_battle_start(''guard'')') like '%dorme%', 'A3: il Custode non si sveglia prima';
  assert pg_temp.err('select public.adv_event(''gate'')') like '%chiusa%', 'A3: la Porta è chiusa';
  r := public.adv_event('talk', 'orfeo'); assert r->>'msg' = 'quest:1', 'A3: missione avviata';
  for k in 1..3 loop r := pg_temp.win('wisp'); assert r->>'result' = 'won', format('A3: spiritello %s (%s)', k, r); end loop;
  assert (r->'gain'->>'quest')::int = 2 and public._adv_get(pg_temp.uid('Nuova'), 'valle.main') = 2, 'A3: bosco liberato';
  assert pg_temp.err('select public.adv_event(''chest'')') like '%Custode%', 'A3: prima il Custode';
  r := pg_temp.win('guard'); assert r->>'result' = 'won', format('A3: Custode (%s)', r);
  bal0 := pg_temp.bal('Nuova');
  r := public.adv_event('chest'); assert r->>'msg' = 'quest:3' and (r->'gain'->>'bc')::int = 25 and pg_temp.bal('Nuova') = bal0 + 25, format('A3: scrigno (%s)', r->'gain');
  assert exists (select 1 from public.adv_inventory where user_id = pg_temp.uid('Nuova') and item_id = 'amuleto_lucciola'), 'A3: amuleto della lucciola';
  assert pg_temp.err('select public.adv_event(''chest'')') like '%vuoto%', 'A3: lo scrigno si apre una volta';
  r := public.adv_event('talk', 'orfeo'); assert r->>'msg' = 'quest:4', 'A3: Sigillo consegnato';
  r := public.adv_event('gate'); assert r->>'msg' = 'quest:5' and (r->'gain'->>'bc')::int = 100 and r->'state'->'hero'->>'title' = 'Custode della Valle', format('A3: Porta (%s)', r->'gain');
  r := public.adv_event('gate'); assert r->'gain' = 'null'::jsonb, 'A3: il premio della Porta è uno solo';
  insert into t_log (msg) values ('OK A3 — Capitolo 1 completo, nell''ordine giusto, premi una volta sola');

  -- A4: la missione di Mira
  perform pg_temp.as_('Altro');
  assert pg_temp.err('select public.adv_event(''herb'', ''0'')') like '%Non ti serve%', 'A4: erbe solo dopo aver parlato con Mira';
  perform public.adv_event('talk', 'mira'); perform public.adv_event('herb', '0');
  assert pg_temp.err('select public.adv_event(''herb'', ''0'')') like '%già raccolta%', 'A4: niente doppioni';
  perform public.adv_event('herb', '1'); r := public.adv_event('herb', '2'); assert r->>'msg' = 'side:2', 'A4: tre erbe';
  r := public.adv_event('talk', 'mira'); assert r->>'msg' = 'side:3' and (r->'state'->'hero'->>'potions')::int = 5, format('A4: pozioni (%s)', r->'state'->'hero'->>'potions');
  insert into t_log (msg) values ('OK A4 — missione di Mira: tre erbe, tre pozioni, nessun doppione');

  -- A5: limite giornaliero dei BC combattendo
  update public.system_settings set value_int = 10 where key = 'adv_bc_day';
  update public.adv_heroes set level = 30 where user_id = pg_temp.uid('Altro'); perform public.adv_event('well');
  bal0 := pg_temp.bal('Altro');
  for k in 1..6 loop perform pg_temp.win('slime'); end loop;
  assert pg_temp.bal('Altro') = bal0 + 10 and (public.adv_state()->>'bc_today')::int = 10, format('A5: limite (%s)', pg_temp.bal('Altro') - bal0);
  update public.system_settings set value_int = 200 where key = 'adv_bc_day';
  insert into t_log (msg) values ('OK A5 — combattendo si guadagnano al massimo i BC del limite giornaliero');

  -- A6: sicurezza delle battaglie
  b := public.adv_battle_start('slime');
  assert pg_temp.err_as('Nuova', format('select public.adv_battle_act(%L, ''atk'')', b->>'id')) like '%inesistente%', 'A6: la battaglia degli altri non si tocca';
  perform pg_temp.as_('Altro');
  assert pg_temp.err('select public.adv_battle_start(''drago'')') like '%sconosciuto%', 'A6: nemici inventati';
  update public.adv_heroes set mp = 0 where user_id = pg_temp.uid('Altro');
  assert pg_temp.err(format('select public.adv_battle_act(%L, ''arc'')', b->>'id')) like '%Energia%', 'A6: niente Lama arcana senza energia';
  r := pg_temp.win('slime');
  assert pg_temp.err(format('select public.adv_battle_act(%L, ''atk'')', b->>'id')) like '%finita%', 'A6: battaglia chiusa (una sola aperta alla volta)';
  insert into t_log (msg) values ('OK A6 — battaglie: solo le proprie, solo nemici veri, energia controllata');

  -- A7: sconfitta senza perdite
  update public.adv_heroes set level = 1, hp = 1, pos_x = 5, pos_y = 9 where user_id = pg_temp.uid('Altro');
  b := public.adv_battle_start('wisp'); r := public.adv_battle_act((b->>'id')::uuid, 'pot');
  update public.adv_heroes set hp = 1 where user_id = pg_temp.uid('Altro');
  k := 0; loop k := k + 1; r := public.adv_battle_act((b->>'id')::uuid, 'atk'); exit when r->>'result' is not null or k > 30; update public.adv_heroes set hp = 1 where user_id = pg_temp.uid('Altro'); end loop;
  if r->>'result' = 'lost' then
    s := public.adv_state(); assert (s->'hero'->>'hp')::int = (s->'hero'->>'max_hp')::int and (s->'hero'->>'x')::numeric = 14, 'A7: svenuto, riportato in piazza con la vita piena';
    insert into t_log (msg) values ('OK A7 — chi sviene torna in piazza con la vita piena, senza perdere nulla');
  else insert into t_log (msg) values ('-- A7: lo spiritello è stato sconfitto prima (esito casuale), prova non conclusiva'); end if;

  -- A8: equipaggiamento
  perform pg_temp.as_('Vet');
  assert pg_temp.err('select public.adv_equip(''lama_runica'')') like '%Non hai%', 'A8: solo oggetti posseduti';
  r := public.adv_equip('spada_legno'); s := public.adv_state();
  assert not exists (select 1 from jsonb_array_elements(s->'items') x where x->>'id' = 'spada_ferro' and (x->>'equipped')::boolean), 'A8: un oggetto per posto';
  perform public.adv_set_ally('pet_ranocchio'); s := public.adv_state(); assert (s->'hero'->'ally'->>'name') = 'Ranocchio Scintilla', 'A8: cambio alleato';
  insert into t_log (msg) values ('OK A8 — equipaggiamento e alleati: un oggetto per posto, solo ciò che si possiede');

  -- A10: aspetto
  r := public.adv_set_look('{"cape":"mantello_cacciatore","skin":9,"aura":false}');
  assert r->>'cape' = 'mantello_cacciatore' and (r->>'skin')::int = 5 and not (r->>'aura')::boolean, format('A10: veterano (%s)', r);
  perform pg_temp.as_('Nuova');
  assert pg_temp.err('select public.adv_set_look(''{"cape":"mantello_veterano"}'')') like '%non sbloccato%', 'A10: mantello del veterano solo ai veterani';
  assert pg_temp.err('select public.adv_set_look(''{"aura":true}'')') like '%non sbloccata%', 'A10: aura solo dalla Torre';
  r := public.adv_set_look('{"cape":"smeraldo","hair":3}'); assert r->>'cape' = 'smeraldo' and (r->>'hair')::int = 3, 'A10: mantelli di base per tutti';
  assert pg_temp.err('select public.adv_set_title(''Scalatore della Torre · piano 1050'')') like '%non posseduto%', 'A10: titoli solo propri';
  insert into t_log (msg) values ('OK A10 — aspetto: mantelli di base per tutti, ornamenti speciali solo a chi li ha guadagnati');

  -- A9: niente accesso diretto alle tabelle
  assert pg_temp.err('set local role authenticated; select count(*) from public.adv_heroes') like '%permission%', 'A9: tabelle chiuse';
  reset role;
  insert into t_log (msg) values ('OK A9 — tabelle dell''Avventura chiuse al browser');
end $$;
select msg as risultato from t_log order by n;
rollback;
