-- =====================================================================
-- TEST DELLA MIGRAZIONE 058 (notifiche delle sfide). SOLO su un database di PROVA vuoto, DOPO la 058. Finisce con ROLLBACK: non lascia dati.
-- =====================================================================
begin;
do $$ begin
  if exists (select 1 from public.profiles) then
    raise exception 'TEST NON ESEGUITO: questo database contiene già dati. Eseguilo solo su un database di prova vuoto. Non è stato modificato nulla.';
  end if;
end $$;
create temp table t_log (n serial, msg text);
create function pg_temp.uid(n text) returns uuid language sql immutable as $$ select md5('tempio-notifiche-sfide-' || n)::uuid $$;
create function pg_temp.as_(n text) returns text language sql as $$ select set_config('request.jwt.claims', json_build_object('sub', pg_temp.uid(n), 'role', 'authenticated')::text, true) $$;
create function pg_temp.last(n text) returns public.notifications language sql as $$ select * from public.notifications where user_id = pg_temp.uid(n) order by created_at desc, id limit 1 $$;
create function pg_temp.cnt(n text, k text) returns integer language sql as $$ select count(*)::int from public.notifications where user_id = pg_temp.uid(n) and kind = k $$;
do $$ declare n text; begin
  foreach n in array array['Admin','Ann','Bob','Cal'] loop
    insert into auth.users (id, email, aud, role) values (pg_temp.uid(n), lower(n) || '@test.local', 'authenticated', 'authenticated');
    perform pg_temp.as_(n); perform public.register_profile(n);
  end loop;
end $$;
do $$ declare m uuid; x public.notifications; k0 integer;
begin
  -- S1: nuova sfida con messaggio
  perform pg_temp.as_('Ann'); m := public.ladder_challenge(pg_temp.uid('Bob'), 'Advanced', 'Sabato?', 'req-notif-1', 'ladder');
  x := pg_temp.last('Bob');
  assert x.kind = 'ladder_challenge' and x.title like '%Ann ti ha sfidato%' and x.body like '%Sabato?%' and x.url = 'index.html#/sfide', format('S1: %s', to_jsonb(x));
  insert into t_log (msg) values ('OK S1 — sfida: «' || x.title || '» / ' || x.body);
  -- S2: accettata
  perform pg_temp.as_('Bob'); perform public.ladder_respond(m, true);
  x := pg_temp.last('Ann'); assert x.kind = 'ladder_accepted' and x.title like '%Bob ha accettato%', format('S2: %s', to_jsonb(x));
  insert into t_log (msg) values ('OK S2 — accettata: «' || x.title || '»');
  -- S3: Bob invia «ho perso 1-2» → Ann deve confermare: per lei è «hai vinto 2-1»
  perform public.ladder_report(m, 'challenger', '2-1');
  x := pg_temp.last('Ann'); assert x.kind = 'ladder_reported' and x.body like '%hai vinto 2-1%', format('S3: %s', to_jsonb(x));
  assert pg_temp.cnt('Bob', 'ladder_reported') = 0, 'S3: chi invia non riceve';
  insert into t_log (msg) values ('OK S3 — risultato: «' || x.title || '» / ' || x.body);
  -- S4: Ann conferma → tutti e due ricevono l'esito con l'Elo
  perform pg_temp.as_('Ann'); perform public.ladder_confirm(m);
  x := pg_temp.last('Ann'); assert x.kind = 'ladder_result' and x.title like '%Vittoria con Bob%' and x.body like '%Elo +%', format('S4 Ann: %s', to_jsonb(x));
  insert into t_log (msg) values ('OK S4 — esito Ann: «' || x.title || '» / ' || x.body);
  x := pg_temp.last('Bob'); assert x.kind = 'ladder_result' and x.title like '%Sconfitta con Ann%' and x.body like '%Elo -%', format('S4 Bob: %s', to_jsonb(x));
  insert into t_log (msg) values ('OK S4 — esito Bob: «' || x.title || '» / ' || x.body);
  -- S5: annullata da chi l'ha lanciata → avvisato solo l'altro
  perform pg_temp.as_('Cal'); m := public.ladder_challenge(pg_temp.uid('Ann'), 'Edison', null, 'req-notif-2', 'ladder');
  perform public.ladder_cancel(m);
  assert pg_temp.cnt('Ann', 'ladder_cancelled') = 1 and pg_temp.cnt('Cal', 'ladder_cancelled') = 0, 'S5: annullata';
  insert into t_log (msg) values ('OK S5 — annullata: avvisato solo l''avversario');
  -- S6: scaduta → avvisato chi l'aveva lanciata
  perform pg_temp.as_('Cal'); m := public.ladder_challenge(pg_temp.uid('Bob'), 'Advanced', null, 'req-notif-3', 'ladder');
  update public.ladder_matches set expires_at = clock_timestamp() - interval '1 minute' where id = m;
  perform public.ladder_expire();
  assert pg_temp.cnt('Cal', 'ladder_expired') = 1, 'S6: scaduta';
  insert into t_log (msg) values ('OK S6 — scaduta: avvisato chi l''aveva lanciata');
  -- S7: preferenza Ladder spenta → niente avvisi
  perform pg_temp.as_('Bob'); perform public.notif_set_prefs(true, false, true); k0 := (select count(*) from public.notifications where user_id = pg_temp.uid('Bob'));
  perform pg_temp.as_('Ann'); m := public.ladder_challenge(pg_temp.uid('Bob'), 'Edison', null, 'req-notif-4', 'ladder');
  assert (select count(*) from public.notifications where user_id = pg_temp.uid('Bob')) = k0, 'S7: preferenza rispettata';
  insert into t_log (msg) values ('OK S7 — con la preferenza Ladder spenta non arriva nulla');
  -- S8: notifica di prova
  perform pg_temp.as_('Cal'); perform public.push_send_test();
  assert pg_temp.cnt('Cal', 'test') = 1 and (pg_temp.last('Cal')).url = 'index.html#/profilo', 'S8: prova';
  insert into t_log (msg) values ('OK S8 — notifica di prova');
end $$;
select msg as risultato from t_log order by n;
rollback;
