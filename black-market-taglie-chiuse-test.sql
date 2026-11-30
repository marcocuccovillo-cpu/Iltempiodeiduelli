-- =====================================================================
-- TEST DELLA MIGRAZIONE 057 (chiusura delle taglie). SOLO su un database di PROVA vuoto, DOPO la 057.
-- Riapre per un attimo le taglie (solo dentro il test), ne crea tre, le chiude con la funzione della 057 e controlla rimborsi e blocco.
-- Finisce con ROLLBACK: non lascia dati.
-- =====================================================================
begin;
do $$ begin
  if exists (select 1 from public.profiles) then
    raise exception 'TEST NON ESEGUITO: questo database contiene già dati. Eseguilo solo su un database di prova vuoto. Non è stato modificato nulla.';
  end if;
end $$;
create temp table t_log (n serial, msg text);
create function pg_temp.uid(n text) returns uuid language sql immutable as $$ select md5('tempio-taglie-chiuse-' || n)::uuid $$;
create function pg_temp.as_(n text) returns text language sql as $$ select set_config('request.jwt.claims', json_build_object('sub', pg_temp.uid(n), 'role', 'authenticated')::text, true) $$;
create function pg_temp.bal(n text) returns integer language sql as $$ select balance from public.wallets where user_id = pg_temp.uid(n) $$;
create temp table t_before (who text primary key, bal integer);
do $$ declare n text; begin
  update public.system_settings set value_int = 1 where key = 'bounties_enabled';      -- solo per creare le taglie di prova
  foreach n in array array['Admin','Ann','Bob','Cal'] loop
    insert into auth.users (id, email, aud, role) values (pg_temp.uid(n), lower(n) || '@test.local', 'authenticated', 'authenticated');
    perform pg_temp.as_(n); perform public.register_profile(n); perform public.update_my_profile(null, true);
  end loop;
  perform pg_temp.as_('Ann'); perform public.create_bounty(pg_temp.uid('Bob'), 100, null, 'req-ann-1');
  perform pg_temp.as_('Cal'); perform public.create_bounty(pg_temp.uid('Bob'), 50, null, 'req-cal-1'); perform public.create_bounty(pg_temp.uid('Ann'), 50, null, 'req-cal-2');
  insert into t_before select x, pg_temp.bal(x) from unnest(array['Ann','Bob','Cal']) x;
  update public.system_settings set value_int = 0 where key = 'bounties_enabled';
end $$;
do $$ declare e text; r jsonb; begin
  r := public._bounties_close_all();
  assert (r->>'cancelled')::int = 3 and (r->>'refunded_bc')::int = 200, format('C1: esito (%s)', r);
  -- C1: rimborsi
  assert (select count(*) from public.bounties where status in ('active','under_review')) = 0, 'C1: nessuna taglia aperta';
  assert pg_temp.bal('Ann') = (select bal from t_before where who = 'Ann') + 100, 'C1: Ann rimborsata';
  assert pg_temp.bal('Cal') = (select bal from t_before where who = 'Cal') + 100, 'C1: Cal rimborsato (50 + 50)';
  assert pg_temp.bal('Bob') = (select bal from t_before where who = 'Bob'), 'C1: Bob invariato';
  assert (select count(*) from public.ledger_entries where kind = 'bounty_refund') = 3, 'C1: tre movimenti';
  insert into t_log (msg) values ('OK C1 — 3 taglie annullate, 200 BC restituiti ai creatori');
  -- C2: niente taglie nuove
  perform pg_temp.as_('Ann');
  begin perform public.create_bounty(pg_temp.uid('Cal'), 50, null, 'req-ann-2'); e := null; exception when others then e := sqlerrm; end;
  assert e like '%non sono più disponibili%', format('C2: blocco (%s)', e);
  assert pg_temp.bal('Ann') = (select bal from t_before where who = 'Ann') + 100, 'C2: nessun addebito';
  insert into t_log (msg) values ('OK C2 — una taglia nuova viene rifiutata e non addebita nulla');
end $$;
-- C3: una seconda chiusura non ripaga
do $$ begin
  assert (public._bounties_close_all()->>'cancelled')::int = 0, 'C3: niente da chiudere';
  assert (select count(*) from public.ledger_entries where kind = 'bounty_refund') = 3, 'C3: nessun doppio rimborso';
  insert into t_log (msg) values ('OK C3 — rieseguita: nessun doppio rimborso');
end $$;
select msg as risultato from t_log order by n;
rollback;
