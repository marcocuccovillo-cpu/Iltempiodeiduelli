-- =====================================================================
-- TEST DELLA MIGRAZIONE 063 (Ladder a ranghi). SOLO su un database di PROVA vuoto, DOPO tutte le migrazioni fino alla 063.
-- Finisce con ROLLBACK: non lascia dati. Se un controllo fallisce compare un errore con il nome dello scenario.
-- =====================================================================
begin;
do $$ begin
  if exists (select 1 from public.profiles) then
    raise exception 'TEST NON ESEGUITO: questo database contiene già dati. Eseguilo solo su un database di prova vuoto. Non è stato modificato nulla.';
  end if;
end $$;
create temp table t_log (n serial, msg text);
create function pg_temp.uid(n text) returns uuid language sql immutable as $$ select md5('tempio-ranghi-' || n)::uuid $$;
create function pg_temp.as_(n text) returns text language sql as $$ select set_config('request.jwt.claims', json_build_object('sub', pg_temp.uid(n), 'role', 'authenticated')::text, true) $$;
create function pg_temp.err(q text) returns text language plpgsql as $$ begin execute q; return null; exception when others then return sqlerrm; end $$;
create function pg_temp.err_as(n text, q text) returns text language plpgsql as $$ begin perform pg_temp.as_(n); return pg_temp.err(q); end $$;
create function pg_temp.rk(n text) returns text language sql as $$
  select tier || '/' || points || '/' || loss_streak from public.ladder_ranks where user_id = pg_temp.uid(n) and format = 'Advanced' $$;
create function pg_temp.set_rk(n text, t integer, p integer, s integer default 0) returns void language sql as $$
  update public.ladder_ranks set tier = t, points = p, loss_streak = s where user_id = pg_temp.uid(n) and format = 'Advanced' $$;
-- gioca e chiude: a sfida b, vince chi è indicato (a | b | draw)
create function pg_temp.fin(id uuid, a text, b text, w text) returns void language plpgsql as $$
begin
  perform pg_temp.as_(b); perform public.ladder_respond(id, true);
  perform pg_temp.as_(a); perform public.ladder_report(id, case w when 'a' then 'challenger' when 'b' then 'opponent' else 'draw' end, case w when 'a' then '2-0' when 'b' then '0-2' else '1-1' end);
  perform pg_temp.as_(b); perform public.ladder_confirm(id);
end $$;
create function pg_temp.play(a text, b text, w text) returns uuid language plpgsql as $$
declare id uuid; begin perform pg_temp.as_(a); id := public.ladder_challenge(pg_temp.uid(b), 'Advanced', null, gen_random_uuid()::text); perform pg_temp.fin(id, a, b, w); return id; end $$;
create function pg_temp.promo(a text, b text, w text) returns uuid language plpgsql as $$
declare id uuid; begin perform pg_temp.as_(a); id := public.ladder_promo_challenge(pg_temp.uid(b), 'Advanced', null, gen_random_uuid()::text); perform pg_temp.fin(id, a, b, w); return id; end $$;

do $$ declare n text; begin
  foreach n in array array['Admin','Anna','Bruno','Carla','Dario','Elena','Fuori'] loop
    insert into auth.users (id, email, aud, role) values (pg_temp.uid(n), lower(n) || '@test.local', 'authenticated', 'authenticated');
    perform pg_temp.as_(n); perform public.register_profile(n);
  end loop;
  perform pg_temp.as_('Admin'); perform public.admin_set_setting('ladder_max_pair_per_day', 50, 'test dei ranghi');
end $$;

do $$
declare v_id uuid; r jsonb; e text;
begin
  -- R1: iscrizione
  e := pg_temp.err_as('Anna', format('select public.ladder_challenge(%L, ''Advanced'', null, %L)', pg_temp.uid('Bruno'), gen_random_uuid()));
  assert e like '%Iscriviti prima%', format('R1: senza iscrizione niente sfide (%s)', e);
  perform pg_temp.as_('Anna'); r := public.ladder_join('Advanced');
  assert (r->>'tier')::int = 1 and r->>'rank_name' = public.ladder_rank_name(1) and (r->>'points')::int = 0, format('R1: si parte dal rango I (%s)', r);
  e := pg_temp.err_as('Anna', format('select public.ladder_challenge(%L, ''Advanced'', null, %L)', pg_temp.uid('Bruno'), gen_random_uuid()));
  assert e like '%non è iscritto%', format('R1: avversario non iscritto (%s)', e);
  perform pg_temp.as_('Anna'); perform public.ladder_join('Advanced');              -- doppia iscrizione: nessun effetto
  foreach e in array array['Bruno','Carla','Dario','Elena'] loop perform pg_temp.as_(e); perform public.ladder_join('Advanced'); end loop;
  assert (select count(*) from public.ladder_ranks) = 5, 'R1: cinque iscritti';
  insert into t_log (msg) values ('OK R1 — iscrizione: si parte dal rango I, si sfida solo tra iscritti');

  -- R2: punti, tetto e promozione
  perform pg_temp.play('Anna', 'Bruno', 'a'); perform pg_temp.play('Anna', 'Carla', 'a');
  assert pg_temp.rk('Anna') = '1/2/0' and pg_temp.rk('Bruno') = '1/0/1', format('R2: due vittorie (%s, %s)', pg_temp.rk('Anna'), pg_temp.rk('Bruno'));
  e := pg_temp.err_as('Anna', format('select public.ladder_promo_challenge(%L, ''Advanced'', null, %L)', pg_temp.uid('Dario'), gen_random_uuid()));
  assert e like '%servono 3 vittorie%', format('R2: promozione bloccata con 2 punti (%s)', e);
  perform pg_temp.play('Anna', 'Dario', 'a'); perform pg_temp.play('Anna', 'Elena', 'a');
  assert pg_temp.rk('Anna') = '1/3/0', format('R2: tetto di 3 punti (%s)', pg_temp.rk('Anna'));
  assert exists (select 1 from public.notifications where user_id = pg_temp.uid('Anna') and kind = 'ladder_promo_ready'), 'R2: avviso promozione sbloccata';
  perform pg_temp.set_rk('Carla', 2, 0);
  e := pg_temp.err_as('Anna', format('select public.ladder_promo_challenge(%L, ''Advanced'', null, %L)', pg_temp.uid('Carla'), gen_random_uuid()));
  assert e like '%stesso rango%', format('R2: promozione solo contro lo stesso rango (%s)', e);
  v_id := pg_temp.promo('Anna', 'Bruno', 'b');
  assert (select promo from public.ladder_matches where ladder_matches.id = v_id), 'R2: segnata come promozione';
  assert pg_temp.rk('Anna') = '1/2/0' and pg_temp.rk('Bruno') = '1/1/0', format('R2: promozione persa: si torna a 2 punti (%s, %s)', pg_temp.rk('Anna'), pg_temp.rk('Bruno'));
  perform pg_temp.play('Anna', 'Dario', 'a');
  v_id := pg_temp.promo('Anna', 'Dario', 'a');
  assert pg_temp.rk('Anna') = '2/0/0', format('R2: promossa al rango II (%s)', pg_temp.rk('Anna'));
  assert (select rank_name from public.ladder_rank_standings_v where user_id = pg_temp.uid('Anna') and format = 'Advanced') = public.ladder_rank_name(2), 'R2: classifica';
  assert exists (select 1 from public.notifications where user_id = pg_temp.uid('Anna') and kind = 'ladder_rank' and ref_id = v_id), 'R2: avviso di promozione';
  insert into t_log (msg) values ('OK R2 — 3 vittorie sbloccano la promozione contro lo stesso rango; persa si torna a 2 punti, vinta si sale');

  -- R3: sconfitte e retrocessione
  perform pg_temp.set_rk('Elena', 3, 1, 0); perform pg_temp.set_rk('Carla', 3, 0, 0); perform pg_temp.set_rk('Dario', 3, 0, 0);
  perform pg_temp.play('Elena', 'Carla', 'b');
  assert pg_temp.rk('Elena') = '3/0/0', format('R3: una sconfitta toglie un punto (%s)', pg_temp.rk('Elena'));
  perform pg_temp.play('Elena', 'Carla', 'b'); perform pg_temp.play('Elena', 'Dario', 'b');
  assert pg_temp.rk('Elena') = '3/0/2', format('R3: a 0 punti si contano le sconfitte di fila (%s)', pg_temp.rk('Elena'));
  perform pg_temp.play('Elena', 'Carla', 'b');
  assert pg_temp.rk('Elena') = '2/0/0', format('R3: terza sconfitta di fila: si scende (%s)', pg_temp.rk('Elena'));
  perform pg_temp.set_rk('Elena', 1, 0, 2); perform pg_temp.set_rk('Bruno', 1, 0, 0);
  perform pg_temp.play('Elena', 'Bruno', 'b');
  assert pg_temp.rk('Elena') = '1/0/3', format('R3: dal rango I non si scende (%s)', pg_temp.rk('Elena'));
  perform pg_temp.play('Elena', 'Bruno', 'a');
  assert pg_temp.rk('Elena') = '1/1/0', format('R3: una vittoria azzera la serie (%s)', pg_temp.rk('Elena'));
  insert into t_log (msg) values ('OK R3 — le sconfitte tolgono punti; a 0 punti 3 sconfitte di fila fanno scendere; mai sotto il rango I');

  -- R4: ranghi lontani, pareggi
  perform pg_temp.set_rk('Carla', 4, 1, 0); perform pg_temp.set_rk('Bruno', 1, 1, 0);
  perform pg_temp.play('Carla', 'Bruno', 'a');
  assert pg_temp.rk('Carla') = '4/1/0' and pg_temp.rk('Bruno') = '1/1/0', format('R4: ranghi lontani: il rango non cambia (%s, %s)', pg_temp.rk('Carla'), pg_temp.rk('Bruno'));
  assert (select count(*) from public.ladder_rank_log where event = 'nocount') = 2, 'R4: segnata come «non conta»';
  perform pg_temp.set_rk('Dario', 4, 2, 0);
  perform pg_temp.play('Carla', 'Dario', 'draw');
  assert pg_temp.rk('Carla') = '4/1/0' and pg_temp.rk('Dario') = '4/2/0', 'R4: il pareggio non cambia nulla';
  insert into t_log (msg) values ('OK R4 — tra ranghi lontani conta solo l''Elo; il pareggio non cambia il rango');

  -- R5: abbinamento automatico
  perform pg_temp.set_rk('Anna', 4, 0, 0); perform pg_temp.set_rk('Bruno', 1, 0, 0); perform pg_temp.set_rk('Elena', 1, 0, 0);
  perform pg_temp.as_('Carla'); r := public.ladder_find('Advanced', false, 'find-carla-1');
  assert (r->>'opponent')::uuid = pg_temp.uid('Anna'), format('R5: sceglie il rango più vicino (%s)', r);
  assert (select matched and not promo and status = 'pending' from public.ladder_matches m where m.id = (r->>'id')::uuid), 'R5: sfida automatica creata';
  assert public.ladder_find('Advanced', false, 'find-carla-1') = r, 'R5: richiesta ripetuta: nessun doppione';
  assert exists (select 1 from public.notifications where user_id = pg_temp.uid('Anna') and kind = 'ladder_challenge' and ref_id = (r->>'id')::uuid), 'R5: l''avversario riceve la sfida';
  perform pg_temp.set_rk('Elena', 4, 3, 0);
  perform pg_temp.as_('Elena'); r := public.ladder_find('Advanced', true, 'find-elena-1');
  assert (r->>'opponent')::uuid in (pg_temp.uid('Carla'), pg_temp.uid('Dario'), pg_temp.uid('Anna'))
     and (select promo and matched from public.ladder_matches m where m.id = (r->>'id')::uuid), format('R5: promozione abbinata nello stesso rango (%s)', r);
  perform pg_temp.set_rk('Bruno', 1, 3, 0);
  e := pg_temp.err_as('Bruno', 'select public.ladder_find(''Advanced'', true, ''find-bruno-1'')');
  assert e like '%Nessun duellante del tuo rango%', format('R5: nessuno dello stesso rango libero (%s)', e);
  e := pg_temp.err_as('Fuori', 'select public.ladder_find(''Advanced'', false, ''find-fuori-1'')');
  assert e like '%Iscriviti prima%', 'R5: serve l''iscrizione';
  insert into t_log (msg) values ('OK R5 — abbinamento automatico: il più vicino per rango ed Elo, promozione nello stesso rango');

  -- R6: annullamento di un match chiuso
  perform pg_temp.set_rk('Bruno', 1, 3, 0); perform pg_temp.set_rk('Fuori', 1, 0, 0);
  perform pg_temp.as_('Fuori'); perform public.ladder_join('Advanced');
  v_id := pg_temp.promo('Bruno', 'Fuori', 'a');
  assert pg_temp.rk('Bruno') = '2/0/0', 'R6: promosso';
  perform pg_temp.as_('Admin'); perform public.admin_ladder_cancel_closed(v_id, 'test: risultato inventato');
  assert pg_temp.rk('Bruno') = '1/3/0' and pg_temp.rk('Fuori') = '1/0/0', format('R6: ranghi ripristinati (%s, %s)', pg_temp.rk('Bruno'), pg_temp.rk('Fuori'));
  insert into t_log (msg) values ('OK R6 — se l''amministratore annulla un match chiuso, i ranghi tornano com''erano');

  -- R7: le tabelle si leggono ma non si scrivono dal browser
  perform pg_temp.as_('Anna');
  begin execute 'set local role authenticated';
    begin update public.ladder_ranks set tier = 6; raise exception 'SCRITTO'; exception when insufficient_privilege then null; end;
    execute 'reset role';
  end;
  insert into t_log (msg) values ('OK R7 — ranghi in sola lettura per i giocatori');
end $$;
select msg as risultato from t_log order by n;
rollback;
