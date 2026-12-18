-- =====================================================================
-- TEST DELLA MIGRAZIONE 070 (tornei settimanali). SOLO su un database di PROVA vuoto, DOPO tutte le migrazioni fino alla 070.
-- Finisce con ROLLBACK: non lascia dati. Se un controllo fallisce compare un errore con il nome dello scenario.
-- Nota: usa tornei del giorno d'oggi alle 23:59; non eseguirlo nell'ultimo minuto della giornata.
-- =====================================================================
begin;
do $$ begin
  if exists (select 1 from public.profiles) then
    raise exception 'TEST NON ESEGUITO: questo database contiene già dati. Eseguilo solo su un database di prova vuoto. Non è stato modificato nulla.';
  end if;
end $$;
create temp table t_log (n serial, msg text);
create function pg_temp.uid(n text) returns uuid language sql immutable as $$ select md5('tempio-wk-' || n)::uuid $$;
create function pg_temp.as_(n text) returns text language sql as $$ select set_config('request.jwt.claims', json_build_object('sub', pg_temp.uid(n), 'role', 'authenticated')::text, true) $$;
create function pg_temp.err(q text) returns text language plpgsql as $$ begin execute q; return null; exception when others then return sqlerrm; end $$;
create function pg_temp.dow(k integer default 0) returns integer language sql as $$ select extract(isodow from public._run_today() + k)::integer $$;
create temp table t_ids (k text primary key, id uuid);
grant all on t_ids, t_log to public;

do $$ declare n text; begin
  foreach n in array array['Admin','Anna','Bruno','Carla'] loop
    insert into auth.users (id, email, aud, role) values (pg_temp.uid(n), lower(n) || '@test.local', 'authenticated', 'authenticated');
    perform pg_temp.as_(n); perform public.register_profile(n);
  end loop;
  update public.profiles set role = 'admin' where id = pg_temp.uid('Admin');
end $$;

-- W1: torneo di oggi alle 23:59 con 2 posti: iscrizioni, completo, ritiro, affluenza visibile
do $$ declare w uuid; e text; v record; begin
  perform pg_temp.as_('Admin');
  w := public.admin_run_weekly_save(null, 'Dragon Store', 'Torneo del giorno', 'Advanced', pg_temp.dow(), '23:59', 2, '5 €', null, true, 'test settimanali');
  insert into t_ids values ('w1', w);
  perform pg_temp.as_('Anna'); perform public.run_weekly_join(w); perform public.run_weekly_join(w);   -- due volte: nessun doppione
  perform pg_temp.as_('Bruno'); perform public.run_weekly_join(w);
  perform pg_temp.as_('Carla'); e := pg_temp.err(format('select public.run_weekly_join(%L)', w));
  if e is null or e not like '%al completo%' then raise exception 'W1 FALLITO: capienza ignorata (%)', e; end if;
  perform pg_temp.as_('Anna'); select * into v from public.run_weeklies_v where id = w;
  if v.next_on <> public._run_today() or v.signups <> 2 or not v.me_in or not v.signups_open then raise exception 'W1 FALLITO: vista %', to_jsonb(v); end if;
  perform pg_temp.as_('Bruno'); perform public.run_weekly_leave(w);
  perform pg_temp.as_('Carla'); perform public.run_weekly_join(w);
  select * into v from public.run_weeklies_v where id = w;
  if v.signups <> 2 or not v.me_in then raise exception 'W1 FALLITO: dopo il ritiro %', to_jsonb(v); end if;
  insert into t_log (msg) values ('W1 ok');
end $$;

-- W2: permessi: un organizzatore crea e modifica solo i suoi tornei; un duellante non può
do $$ declare w uuid; e text; begin
  update public.profiles set role = 'organizer' where id = pg_temp.uid('Bruno');
  perform pg_temp.as_('Bruno');
  w := public.admin_run_weekly_save(null, 'Bruno Games', null, 'Edison', pg_temp.dow(3), '21:00', null, null, 'Porta la decklist', true, 'il mio torneo');
  perform public.admin_run_weekly_save(w, 'Bruno Games', 'Edison Night', 'Edison', pg_temp.dow(3), '21:00', null, null, null, true, 'rinomino il torneo');
  e := pg_temp.err(format('select public.admin_run_weekly_save(%L, ''X Store'', null, ''Advanced'', 1, ''20:00'', null, null, null, true, ''non è mio'')', (select id from t_ids where k = 'w1')));
  if e is null or e not like '%solo i tornei che hai creato%' then raise exception 'W2 FALLITO: organizzatore su torneo altrui (%)', e; end if;
  perform pg_temp.as_('Carla');
  e := pg_temp.err('select public.admin_run_weekly_save(null, ''Carla Shop'', null, ''Advanced'', 1, ''20:00'', null, null, null, true, ''non posso'')');
  if e is null then raise exception 'W2 FALLITO: un duellante crea tornei settimanali'; end if;
  e := pg_temp.err(format('select public.admin_run_weekly_save(null, ''Shop'', null, ''Advanced'', 9, ''20:00'', null, null, null, true, ''giorno errato'')'));
  if e is null then raise exception 'W2 FALLITO: giorno 9 accettato'; end if;
  if (select name from public.run_weeklies where id = w) <> 'Edison Night' then raise exception 'W2 FALLITO: modifica non salvata'; end if;
  insert into t_log (msg) values ('W2 ok');
end $$;

-- W3: torneo già iniziato: iscrizioni chiuse; il RUN registrato dal torneo settimanale prende negozio e formato e conta nell'affluenza
do $$ declare w uuid; w2 uuid; t jsonb; e text; begin
  perform pg_temp.as_('Admin');
  w := public.admin_run_weekly_save(null, 'Games Academy', 'Locals', 'Edison', pg_temp.dow(), '00:00', null, null, null, true, 'test settimanali');
  w2 := public.admin_run_weekly_save(null, 'Altro Negozio', null, 'Advanced', pg_temp.dow(1), '20:00', null, null, null, true, 'test settimanali');
  perform pg_temp.as_('Anna');
  e := pg_temp.err(format('select public.run_weekly_join(%L)', w));
  if e is null or e not like '%chiuse%' then raise exception 'W3 FALLITO: iscrizione a torneo iniziato (%)', e; end if;
  t := public.run_tournament_create('Advanced', 'Ignorato', null, 'Snake-Eye', null, 'wk-test-0001', w);
  if t->>'store' <> 'Games Academy' or t->>'format' <> 'Edison' or t->>'name' <> 'Locals' or (t->>'weekly_id')::uuid <> w then raise exception 'W3 FALLITO: dati dal torneo fisso %', t; end if;
  if not exists (select 1 from public.run_weekly_signups where weekly_id = w and play_on = public._run_today() and user_id = pg_temp.uid('Anna')) then raise exception 'W3 FALLITO: affluenza non registrata'; end if;
  if not exists (select 1 from public.ladder_ranks where user_id = pg_temp.uid('Anna') and format = 'Edison') then raise exception 'W3 FALLITO: iscrizione alla classifica'; end if;
  e := pg_temp.err(format('select public.run_tournament_create(null, null, null, ''Yubel'', null, ''wk-test-0002'', %L)', w));
  if e is null or e not like '%già registrato%' then raise exception 'W3 FALLITO: doppio torneo (%)', e; end if;
  e := pg_temp.err(format('select public.run_tournament_create(null, null, null, ''Yubel'', null, ''wk-test-0003'', %L)', w2));
  if e is null or e not like '%non si gioca%' then raise exception 'W3 FALLITO: torneo di un altro giorno (%)', e; end if;
  t := public.run_tournament_create('Advanced', 'Negozio libero', null, 'Yubel', null, 'wk-test-0004');   -- la RUN normale funziona ancora
  if t->>'weekly_id' is not null then raise exception 'W3 FALLITO: torneo libero collegato'; end if;
  insert into t_log (msg) values ('W3 ok');
end $$;

-- W4: saltare una data avvisa e toglie gli iscritti; ripristinarla la riporta
do $$ declare w uuid := (select id from t_ids where k = 'w1'); r jsonb; e text; begin
  perform pg_temp.as_('Admin');
  r := public.admin_run_weekly_skip(w, public._run_today(), true, 'negozio chiuso per inventario');
  if (r->>'signups_removed')::integer <> 2 or (r->>'next_on')::date <> public._run_today() + 7 then raise exception 'W4 FALLITO: salto %', r; end if;
  if (select count(*) from public.notifications where kind = 'ladder_weekly_off' and user_id in (pg_temp.uid('Anna'), pg_temp.uid('Carla'))) <> 2 then raise exception 'W4 FALLITO: notifiche'; end if;
  perform pg_temp.as_('Anna'); r := public.run_weekly_join(w);
  if (r->>'play_on')::date <> public._run_today() + 7 then raise exception 'W4 FALLITO: iscrizione alla settimana dopo %', r; end if;
  perform pg_temp.as_('Admin');
  e := pg_temp.err(format('select public.admin_run_weekly_skip(%L, %L, true, ''data passata'')', w, public._run_today() - 7));
  if e is null then raise exception 'W4 FALLITO: data passata saltata'; end if;
  e := pg_temp.err(format('select public.admin_run_weekly_skip(%L, %L, true, ''giorno sbagliato'')', w, public._run_today() + 1));
  if e is null then raise exception 'W4 FALLITO: data nel giorno sbagliato'; end if;
  perform public.admin_run_weekly_skip(w, public._run_today(), false, 'inventario rimandato');
  if (select next_on from public.run_weeklies_v where id = w) <> public._run_today() then raise exception 'W4 FALLITO: ripristino'; end if;
  insert into t_log (msg) values ('W4 ok');
end $$;

-- W5: spostare il giorno o sospendere il torneo avvisa gli iscritti delle date future
do $$ declare w uuid := (select id from t_ids where k = 'w1'); n0 integer; begin
  perform pg_temp.as_('Carla'); perform public.run_weekly_join(w);           -- oggi
  n0 := (select count(*) from public.notifications where kind = 'ladder_weekly_off');
  perform pg_temp.as_('Admin');
  perform public.admin_run_weekly_save(w, 'Dragon Store', 'Torneo del giorno', 'Advanced', pg_temp.dow(2), '21:00', 2, null, null, true, 'cambio giorno');
  if exists (select 1 from public.run_weekly_signups where weekly_id = w and play_on >= public._run_today()) then raise exception 'W5 FALLITO: iscrizioni rimaste'; end if;
  if (select count(*) from public.notifications where kind = 'ladder_weekly_off') <> n0 + 2 then raise exception 'W5 FALLITO: notifiche cambio giorno'; end if;
  if (select next_on from public.run_weeklies_v where id = w) <> public._run_today() + 2 then raise exception 'W5 FALLITO: nuova data'; end if;
  perform public.admin_run_weekly_save(w, 'Dragon Store', 'Torneo del giorno', 'Advanced', pg_temp.dow(2), '21:00', 2, null, null, false, 'torneo sospeso');
  if (select next_on from public.run_weeklies_v where id = w) is not null then raise exception 'W5 FALLITO: torneo sospeso con una data'; end if;
  perform pg_temp.as_('Anna');
  if pg_temp.err(format('select public.run_weekly_join(%L)', w)) is null then raise exception 'W5 FALLITO: iscrizione a torneo sospeso'; end if;
  insert into t_log (msg) values ('W5 ok');
end $$;

select msg as esito from t_log order by n;
rollback;
