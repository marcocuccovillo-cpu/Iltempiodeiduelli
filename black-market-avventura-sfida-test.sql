-- =====================================================================
-- TEST DELLA MIGRAZIONE 061 (Avventura: battaglie più impegnative). SOLO su un database di PROVA vuoto, DOPO 059, 060 e 061.
-- Finisce con ROLLBACK: non lascia dati.
-- =====================================================================
begin;
do $$ begin
  if exists (select 1 from public.profiles) then
    raise exception 'TEST NON ESEGUITO: questo database contiene già dati. Eseguilo solo su un database di prova vuoto. Non è stato modificato nulla.';
  end if;
end $$;
create temp table t_log (n serial, msg text);
create function pg_temp.uid(n text) returns uuid language sql immutable as $$ select md5('tempio-sfida-' || n)::uuid $$;
create function pg_temp.as_(n text) returns text language sql as $$ select set_config('request.jwt.claims', json_build_object('sub', pg_temp.uid(n), 'role', 'authenticated')::text, true) $$;
-- combatte fino alla fine: beve una pozione quando la vita scende sotto il 35%
create function pg_temp.fight(p_foe text) returns jsonb language plpgsql as $$
declare b jsonb; r jsonb; i integer := 0; s jsonb;
begin
  b := public.adv_battle_start(p_foe);
  loop i := i + 1; s := public.adv_state();
    r := public.adv_battle_act((b->>'id')::uuid, case when (s->'hero'->>'hp')::int < 0.35 * (s->'hero'->>'max_hp')::int and (s->'hero'->>'potions')::int > 0 then 'pot' else 'atk' end);
    exit when r->>'result' is not null or i > 100; end loop;
  return r;
end $$;
do $$ begin
  insert into auth.users (id, email, aud, role) values (pg_temp.uid('Eroe'), 'eroe@test.local', 'authenticated', 'authenticated');
  perform pg_temp.as_('Eroe'); perform public.register_profile('Eroe');
end $$;
do $$
declare me uuid := pg_temp.uid('Eroe'); r jsonb; b jsonb; k integer; w integer := 0;
begin
  perform pg_temp.as_('Eroe'); perform public.adv_state();
  -- S1: nemici più forti
  assert (public._adv_foe('slime')->>'hp')::int = 34 and (public._adv_foe('witch')->>'hp')::int = 240 and (public._adv_foe('guard')->>'atk')::int = 18, 'S1: nuovi valori';
  insert into t_log (msg) values ('OK S1 — nemici più forti');
  -- S2: entro il livello della regione nessun aumento, oltre +6% vita e +5% attacco per livello
  update public.adv_heroes set level = 5 where user_id = me;
  assert (public._adv_foe('wisp', me)->>'hp')::int = 44, 'S2: livello 5 nella Valle, nessun aumento';
  update public.adv_heroes set level = 16, region = 'palude' where user_id = me;
  r := public._adv_foe('toad', me);
  assert (r->>'hp')::int = 112 and (r->>'atk')::int = 31 and (r->>'xp')::int = 28, format('S2: rospo al livello 16 (%s)', r);
  b := public.adv_battle_start('toad'); assert (b->>'foe_hp')::int = 112 and (b->>'foe_max')::int = 112, 'S2: la battaglia parte con la vita aumentata';
  perform public.adv_battle_act((b->>'id')::uuid, 'run');
  insert into t_log (msg) values ('OK S2 — i nemici crescono solo oltre il livello della regione');
  -- S3: la prima battaglia della Valle resta vincibile al livello 1
  update public.adv_heroes set level = 1, region = 'valle', potions = 0 where user_id = me;
  for k in 1..10 loop perform public.adv_event('well'); r := pg_temp.fight('slime'); if r->>'result' = 'won' then w := w + 1; end if; end loop;
  assert w >= 8, format('S3: melme vinte al livello 1: %s su 10', w);
  insert into t_log (msg) values (format('OK S3 — al livello 1 si battono le melme (%s su 10)', w));
  -- S4: la Strega al livello 12 si batte, ma servono le pozioni
  update public.adv_heroes set level = 12, region = 'palude' where user_id = me; perform public._adv_set(me, 'palude.main', 3);
  w := 0;
  for k in 1..3 loop update public.adv_heroes set potions = 5 where user_id = me; perform public.adv_event('well'); r := pg_temp.fight('witch'); if r->>'result' = 'won' then w := w + 1; exit; end if; end loop;
  assert w = 1, 'S4: Strega vinta con le pozioni';
  assert (select potions from public.adv_heroes where user_id = me) < 5, 'S4: per la Strega serve almeno una pozione';
  insert into t_log (msg) values ('OK S4 — la Strega al livello 12 si batte usando le pozioni');
end $$;
select msg as risultato from t_log order by n;
rollback;
