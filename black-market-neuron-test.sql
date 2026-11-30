-- =====================================================================
-- TEST DELLA MIGRAZIONE 055 (companion NEURON). SOLO su un database di PROVA vuoto. Finisce con ROLLBACK: non lascia dati.
-- =====================================================================
begin;
do $$ begin
  if exists (select 1 from public.profiles) or exists (select 1 from public.events) then
    raise exception 'TEST NON ESEGUITO: questo database contiene già dati. Eseguilo solo su un database di prova vuoto. Non è stato modificato nulla.';
  end if;
end $$;
create temp table t_log (n serial, msg text);
create function pg_temp.uid(n text) returns uuid language sql immutable as $$ select md5('tempio-neuron-' || n)::uuid $$;
create function pg_temp.as_(n text) returns text language sql as $$ select set_config('request.jwt.claims', json_build_object('sub', pg_temp.uid(n), 'role', 'authenticated')::text, true) $$;
create function pg_temp.err(q text) returns text language plpgsql as $$ begin execute q; return null; exception when others then return sqlerrm; end $$;
create function pg_temp.err_as(n text, q text) returns text language plpgsql as $$ begin perform pg_temp.as_(n); return pg_temp.err(q); end $$;

do $$ declare n text; begin
  foreach n in array array['Admin','Org','Ann','Bob','Cal','Dan'] loop
    insert into auth.users (id, email, aud, role) values (pg_temp.uid(n), lower(n) || '@test.local', 'authenticated', 'authenticated');
    perform pg_temp.as_(n); perform public.register_profile(n);
  end loop;
  perform pg_temp.as_('Admin'); perform public.admin_set_role(pg_temp.uid('Org'), 'organizer', 'organizzatore di prova');
end $$;

do $$
declare r jsonb; ev uuid; m1 uuid; m2 uuid; d uuid; n text;
begin
  -- N1: Card Game ID e visibilità
  perform pg_temp.as_('Ann');
  r := public.neuron_profile_set('12 3456-7890', false);
  assert r->>'cgid' = '1234567890' and (r->>'mine')::boolean, format('N1: salvato (%s)', r);
  assert pg_temp.err_as('Ann', $q$select public.neuron_profile_set('abc', false)$q$) like '%sole cifre%', 'N1: formato';
  perform pg_temp.as_('Bob'); r := public.neuron_profile_get(pg_temp.uid('Ann'));
  assert r->'cgid' = 'null'::jsonb and (r->>'has_cgid')::boolean, 'N1: privato per gli altri';
  perform pg_temp.as_('Org'); r := public.neuron_profile_get(pg_temp.uid('Ann'));
  assert r->>'cgid' = '1234567890', 'N1: l''organizzatore lo vede';
  perform pg_temp.as_('Ann'); perform public.neuron_profile_set('1234567890', true);
  perform pg_temp.as_('Bob'); assert public.neuron_profile_get(pg_temp.uid('Ann'))->>'cgid' = '1234567890', 'N1: pubblico';
  insert into t_log (msg) values ('OK N1 — Card Game ID: privato, visibile agli organizzatori, pubblico a scelta');

  -- N2: evento OTS con abbinamenti da NEURON
  perform pg_temp.as_('Org'); ev := public.create_event_ex('OTS NEURON prova', current_date, 1, true);
  perform public.neuron_event_set(ev, true, 'ABC-123');
  assert pg_temp.err_as('Ann', format('select public.neuron_event_set(%L, false)', ev)) is not null, 'N2: solo l''organizzatore';
  foreach n in array array['Ann','Bob','Cal','Dan'] loop perform pg_temp.as_(n); perform public.swiss_join(ev); end loop;
  perform pg_temp.as_('Org'); r := public.swiss_start(ev, 2);
  assert (r->>'neuron')::boolean and (select count(*) from public.matches where event_id = ev) = 0, format('N2: turno aperto senza accoppiamenti (%s)', r);
  assert pg_temp.err_as('Org', format('select public.neuron_event_set(%L, false)', ev)) like '%iscrizioni sono aperte%', 'N2: modalità bloccata a torneo partito';
  perform pg_temp.as_('Ann'); r := public.neuron_event_info(ev);
  assert (r->>'neuron')::boolean and (r->>'me_free')::boolean and jsonb_array_length(r->'candidates') = 3 and r->'cgids' = 'null'::jsonb, format('N2: info (%s)', r);
  m1 := (public.neuron_pair(ev, pg_temp.uid('Bob'))->>'match')::uuid;
  assert pg_temp.err_as('Cal', format('select public.neuron_pair(%L, %L)', ev, pg_temp.uid('Ann'))) like '%già un match%', 'N2: Ann è già abbinata';
  perform pg_temp.as_('Cal'); m2 := (public.neuron_pair(ev, pg_temp.uid('Dan'))->>'match')::uuid;
  perform pg_temp.as_('Org'); r := public.neuron_event_info(ev);
  assert jsonb_array_length(r->'cgids') = 4 and (select x->>'cgid' from jsonb_array_elements(r->'cgids') x where x->>'nickname' = 'Ann') = '1234567890', 'N2: CGID per l''organizzatore';
  -- risultato come nei tornei svizzeri
  perform pg_temp.as_('Ann'); perform public.swiss_report(m1, pg_temp.uid('Ann'));
  assert pg_temp.err_as('Bob', format('select public.neuron_unpair(%L)', m1)) like '%già un risultato%', 'N2: non si toglie dopo un risultato';
  perform pg_temp.as_('Bob'); r := public.swiss_report(m1, pg_temp.uid('Ann'));
  assert r->>'state' = 'closed' and (select status from public.matches where id = m1) = 'verified', 'N2: confermato e verificato';
  perform pg_temp.as_('Dan'); perform public.neuron_unpair(m2);
  assert not exists (select 1 from public.matches where id = m2), 'N2: abbinamento sbagliato tolto';
  perform pg_temp.as_('Cal'); m2 := (public.neuron_pair(ev, pg_temp.uid('Dan'))->>'match')::uuid;
  perform pg_temp.as_('Org'); perform public.swiss_decide(m2, pg_temp.uid('Dan'));
  r := public.swiss_next_round(ev);
  assert (r->>'neuron')::boolean and (r->>'round')::int = 2 and (select count(*) from public.matches where event_id = ev and round = 2) = 0, 'N2: turno 2 vuoto';
  perform pg_temp.as_('Ann'); perform public.neuron_pair(ev, pg_temp.uid('Dan'));
  assert (select count(*) from jsonb_array_elements(public.neuron_events()) x where x->>'id' = ev::text and (x->>'joined')::boolean) = 1, 'N2: elenco eventi NEURON';
  -- un torneo normale continua a generare gli accoppiamenti
  perform pg_temp.as_('Org'); ev := public.create_event_ex('Svizzero normale', current_date, 1, true);
  foreach n in array array['Ann','Bob','Cal','Dan'] loop perform pg_temp.as_(n); perform public.swiss_join(ev); end loop;
  perform pg_temp.as_('Org'); r := public.swiss_start(ev, 2);
  assert (r->>'pairs')::int = 2 and (select count(*) from public.matches where event_id = ev) = 2, 'N2: lo svizzero normale non cambia';
  assert pg_temp.err_as('Ann', format('select public.neuron_pair(%L, %L)', ev, pg_temp.uid('Bob'))) like '%non usa gli abbinamenti%', 'N2: niente abbinamenti a mano negli svizzeri normali';
  insert into t_log (msg) values ('OK N2 — evento OTS: turni senza accoppiamenti, i giocatori indicano l''avversario, risultato confermato, svizzero normale invariato');

  -- N3: deck
  perform pg_temp.as_('Bob');
  d := public.deck_save(null, 'Prova', array[89631139, 89631139, 46986414], array[44508094], '{}');
  assert jsonb_array_length(public.deck_list()) = 1 and (public.deck_list()->0->>'name') = 'Prova', 'N3: salvato';
  perform public.deck_save(d, 'Prova 2', array[89631139], '{}', '{}');
  assert (public.deck_list()->0->>'name') = 'Prova 2' and jsonb_array_length(public.deck_list()->0->'main') = 1, 'N3: aggiornato';
  assert pg_temp.err_as('Ann', format('select public.deck_delete(%L)', d)) like '%inesistente%', 'N3: il deck degli altri non si tocca';
  perform pg_temp.as_('Ann'); assert jsonb_array_length(public.deck_list()) = 0, 'N3: deck separati';
  assert pg_temp.err_as('Bob', $q$select public.deck_save(null, 'X', array[0], '{}', '{}')$q$) like '%non validi%', 'N3: codici';
  perform pg_temp.as_('Bob'); perform public.deck_delete(d); assert jsonb_array_length(public.deck_list()) = 0, 'N3: eliminato';
  insert into t_log (msg) values ('OK N3 — deck: salva, aggiorna, elimina; ognuno vede solo i suoi');
end $$;
select msg as risultato from t_log order by n;
rollback;
