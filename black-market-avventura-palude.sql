-- =====================================================================================
--  IL TEMPIO DEI DUELLI — Migrazione 060: AVVENTURA, Regione 2 «Palude delle Lanterne» + compagni dello Stagno
--  1. COMPAGNI: ogni alleato ricorda lo sprite e il grado del suo compagno dello Stagno (game_pets), così sulla mappa e in battaglia
--     ha lo stesso aspetto che aveva nello Stagno. Si riempie per gli alleati già convertiti e in automatico per i nuovi.
--  2. VIAGGIO: con la Porta del Tempio aperta (Capitolo 1 finito) si va nella Palude (adv_travel); dall'arco della Palude si torna nella Valle.
--  3. CAPITOLO 2 «Le lanterne della palude»: parla con Nonna Ilde al Borgo delle Palafitte → accendi 5 lanterne (diradano la nebbia)
--     → recupera 3 frammenti del Sigillo sconfiggendo i Fuochi fatui → sconfiggi la Strega del Canneto (ogni tre turni lancia una
--     maledizione più forte) → riporta il Sigillo a Ilde (titolo «Lanterna della Palude»). Secondaria: la rete del pescatore Bruno.
--     Nemici: Rospo di torba, Fuoco fatuo; boss Strega del Canneto. Ogni regione ha i suoi nemici; chi sviene torna al villaggio della regione.
--  Riscrive alcune funzioni della 059 (stesse regole della Valle, più la Palude). Non tocca i progressi. Si può rieseguire.
--  Annulla con black-market-avventura-palude-down.sql. Da eseguire DOPO la 059.
-- =====================================================================================
begin;

alter table public.adv_allies add column if not exists sprite text, add column if not exists tier smallint;
create or replace function public._adv_ally_look() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.sprite is null and to_regclass('public.game_pets') is not null then
    execute 'select sprite, tier from public.game_pets where id = $1' into new.sprite, new.tier using new.ally_id;
  end if;
  return new;
end $$;
drop trigger if exists adv_allies_look on public.adv_allies;
create trigger adv_allies_look before insert on public.adv_allies for each row execute function public._adv_ally_look();
do $$ begin
  if to_regclass('public.game_pets') is not null then
    update public.adv_allies a set sprite = p.sprite, tier = p.tier from public.game_pets p where p.id = a.ally_id and a.sprite is null;
  end if;
end $$;

create or replace function public._adv_foe(p_k text) returns jsonb language sql immutable as $$
  select case p_k
    when 'wisp'  then '{"name":"Spiritello d’ombra","hp":24,"atk":7,"def":2,"xp":14,"bc":6}'::jsonb
    when 'slime' then '{"name":"Melma dei campi","hp":18,"atk":5,"def":1,"xp":9,"bc":4}'::jsonb
    when 'guard' then '{"name":"Custode di Vetro","hp":70,"atk":11,"def":4,"xp":60,"bc":40,"boss":true}'::jsonb
    when 'toad'  then '{"name":"Rospo di torba","hp":40,"atk":10,"def":3,"xp":22,"bc":8}'::jsonb
    when 'will'  then '{"name":"Fuoco fatuo","hp":34,"atk":12,"def":2,"xp":24,"bc":8}'::jsonb
    when 'witch' then '{"name":"Strega del Canneto","hp":150,"atk":15,"def":6,"xp":140,"bc":80,"boss":true}'::jsonb
  end $$;

create or replace function public._adv_stats(p_user uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'max_hp', 50 + 10 * h.level + coalesce(sum(i.hp), 0), 'max_mp', 10 + 2 * h.level + coalesce(sum(i.mp), 0),
    'atk', 8 + 2 * h.level + coalesce(sum(i.atk), 0), 'def', 2 + h.level + coalesce(sum(i.def), 0),
    'ally', (select jsonb_build_object('id', a.ally_id, 'name', a.name, 'level', a.level, 'bonus', 1 + a.level, 'sprite', a.sprite, 'tier', a.tier) from public.adv_allies a where a.user_id = p_user and a.active limit 1))
  from public.adv_heroes h left join public.adv_inventory v on v.user_id = h.user_id and v.equipped left join public.adv_items i on i.id = v.item_id
  where h.user_id = p_user group by h.user_id, h.level $$;

create or replace function public.adv_state() returns jsonb language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['user','organizer','moderator','admin']::public.app_role[]); h public.adv_heroes%rowtype; st jsonb;
begin
  if coalesce(public._setting('adv_enabled'), 1) <> 1 then raise exception 'L''Avventura è chiusa per manutenzione'; end if;
  perform public._adv_create(v);
  select * into h from public.adv_heroes where user_id = v;
  st := public._adv_stats(v);
  return jsonb_build_object(
    'hero', jsonb_build_object('level', h.level, 'xp', h.xp, 'need', public._adv_need(h.level), 'hp', least(h.hp, (st->>'max_hp')::int), 'mp', least(h.mp, (st->>'max_mp')::int),
       'potions', h.potions, 'region', h.region, 'x', h.pos_x, 'y', h.pos_y, 'title', h.title) || st,
    'converted', h.converted,
    'progress', coalesce((select jsonb_object_agg(key, val) from public.adv_progress where user_id = v), '{}'::jsonb),
    'items', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'name', i.name, 'slot', i.slot, 'rarity', i.rarity, 'atk', i.atk, 'def', i.def, 'hp', i.hp, 'mp', i.mp, 'descr', i.descr, 'equipped', v2.equipped) order by i.slot, i.atk + i.def desc)
                       from public.adv_inventory v2 join public.adv_items i on i.id = v2.item_id where v2.user_id = v), '[]'::jsonb),
    'allies', coalesce((select jsonb_agg(jsonb_build_object('id', ally_id, 'name', name, 'level', level, 'active', active, 'sprite', sprite, 'tier', tier) order by active desc, level desc, name) from public.adv_allies where user_id = v), '[]'::jsonb),
    'titles', coalesce((select jsonb_agg(title order by rank desc) from public.adv_titles where user_id = v), '[]'::jsonb),
    'look', h.look, 'looks', coalesce((select jsonb_agg(look_id order by look_id) from public.adv_looks where user_id = v), '[]'::jsonb),
    'bc_today', coalesce((select bc from public.adv_bc_days where user_id = v and day = (now() at time zone 'Europe/Rome')::date), 0), 'bc_day', coalesce(public._setting('adv_bc_day'), 200),
    'battle', (select jsonb_build_object('id', b.id, 'foe', b.foe, 'foe_hp', b.foe_hp, 'foe_max', b.foe_max) || public._adv_foe(b.foe) from public.adv_battles b where b.user_id = v and b.status = 'open' order by created_at desc limit 1));
end $$;

create or replace function public.adv_save_pos(p_region text, p_x numeric, p_y numeric) returns void language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['user','organizer','moderator','admin']::public.app_role[]);
begin
  if p_region not in ('valle','palude') then raise exception 'Regione non valida'; end if;
  if p_region <> (select region from public.adv_heroes where user_id = v) then return; end if;     -- si cambia regione solo con adv_travel
  update public.adv_heroes set region = p_region, pos_x = greatest(0, least(43, p_x)), pos_y = greatest(0, least(33, p_y)), updated_at = now() where user_id = v;
end $$;

create or replace function public.adv_event(p_kind text, p_ref text default null) returns jsonb language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['user','organizer','moderator','admin']::public.app_role[]); q integer; side integer; g jsonb := null; msg text; n integer;
  reg text; pq integer; bq integer;
begin
  perform public._adv_create(v);
  perform 1 from public.adv_heroes where user_id = v for update;                         -- un evento alla volta
  q := public._adv_get(v, 'valle.main'); side := public._adv_get(v, 'valle.mira');
  select region into reg from public.adv_heroes where user_id = v; pq := public._adv_get(v, 'palude.main'); bq := public._adv_get(v, 'palude.bruno');
  if p_kind = 'well' then null;                                                            -- il pozzo della Valle e la fonte del Borgo funzionano uguale
  elsif reg = 'palude' and p_kind in ('talk','lamp','net') or (reg = 'palude' and p_kind not in ('talk','well')) then
    if p_kind = 'talk' and p_ref = 'ilde' then
      if pq = 0 then perform public._adv_set(v, 'palude.main', 1); msg := 'pquest:1';
      elsif pq = 4 then perform public._adv_set(v, 'palude.main', 5); insert into public.adv_titles values (v, 'Lanterna della Palude', 60) on conflict do nothing;
        update public.adv_heroes set title = 'Lanterna della Palude' where user_id = v and (title is null or title in ('Veterano della Guerra degli Eroi','Custode della Valle'));
        g := public._adv_gain(v, 120, 150, false, 'il Sigillo della Palude riportato a Ilde', gen_random_uuid()); msg := 'pquest:5';
      else msg := 'talk'; end if;
    elsif p_kind = 'talk' and p_ref = 'bruno' then
      if bq = 0 then perform public._adv_set(v, 'palude.bruno', 1); msg := 'bruno:1';
      elsif bq = 2 then perform public._adv_set(v, 'palude.bruno', 3); update public.adv_heroes set potions = least(99, potions + 3) where user_id = v;
        g := public._adv_gain(v, 30, 40, false, 'la rete di Bruno', gen_random_uuid()); msg := 'bruno:3';
      else msg := 'talk'; end if;
    elsif p_kind = 'lamp' then
      if pq < 1 then raise exception 'Una lanterna spenta. Al Borgo sapranno a cosa serve.'; end if;
      if p_ref is null or p_ref not in ('0','1','2','3','4') then raise exception 'Lanterna inesistente'; end if;
      if public._adv_get(v, 'palude.lamp.' || p_ref) = 1 then raise exception 'Questa lanterna è già accesa'; end if;
      perform public._adv_set(v, 'palude.lamp.' || p_ref, 1);
      g := public._adv_gain(v, 10, 0, false, 'una lanterna accesa', gen_random_uuid());
      select count(*) into n from public.adv_progress where user_id = v and key like 'palude.lamp.%' and val = 1;
      if n >= 5 and pq = 1 then perform public._adv_set(v, 'palude.main', 2); msg := 'pquest:2'; else msg := 'lamp'; end if;
    elsif p_kind = 'net' then
      if bq <> 1 then raise exception 'Una vecchia rete impigliata nelle canne.'; end if;
      perform public._adv_set(v, 'palude.bruno', 2); msg := 'bruno:2';
    else raise exception 'Evento non valido'; end if;
    return jsonb_build_object('msg', msg, 'gain', g, 'state', public.adv_state());
  end if;
  if reg = 'palude' and p_kind <> 'well' then raise exception 'Evento non valido';
  elsif p_kind = 'talk' and p_ref = 'orfeo' then
    if q = 0 then perform public._adv_set(v, 'valle.main', 1); msg := 'quest:1';
    elsif q = 3 then perform public._adv_set(v, 'valle.main', 4); g := public._adv_gain(v, 40, 30, false, 'il Sigillo riportato a Orfeo', gen_random_uuid()); msg := 'quest:4';
    else msg := 'talk'; end if;
  elsif p_kind = 'talk' and p_ref = 'mira' then
    if side = 0 then perform public._adv_set(v, 'valle.mira', 1); msg := 'side:1';
    elsif side = 2 then perform public._adv_set(v, 'valle.mira', 3); update public.adv_heroes set potions = least(99, potions + 3) where user_id = v;
      g := public._adv_gain(v, 25, 40, false, 'le erbe lunari di Mira', gen_random_uuid()); msg := 'side:3';
    else msg := 'talk'; end if;
  elsif p_kind = 'talk' and p_ref = 'talia' then msg := 'talk';
  elsif p_kind = 'well' then                                                              -- il pozzo del villaggio (o la fonte del Borgo): vita ed energia al massimo
    update public.adv_heroes h set hp = (public._adv_stats(v)->>'max_hp')::int, mp = (public._adv_stats(v)->>'max_mp')::int where h.user_id = v; msg := 'rest';
  elsif p_kind = 'herb' then
    if side <> 1 then raise exception 'Non ti serve, per ora'; end if;
    if p_ref is null or p_ref not in ('0','1','2') then raise exception 'Erba inesistente'; end if;
    if public._adv_get(v, 'valle.herb.' || p_ref) = 1 then raise exception 'L''hai già raccolta'; end if;
    perform public._adv_set(v, 'valle.herb.' || p_ref, 1);
    select count(*) into n from public.adv_progress where user_id = v and key like 'valle.herb.%' and val = 1;
    if n >= 3 then perform public._adv_set(v, 'valle.mira', 2); msg := 'side:2'; else msg := 'herb'; end if;
  elsif p_kind = 'chest' then
    if q < 2 then raise exception 'Uno scrigno sigillato. Forse più avanti.'; end if;
    if q > 2 then raise exception 'Lo scrigno è vuoto'; end if;
    if public._adv_get(v, 'valle.boss') = 0 then raise exception 'Il Custode di Vetro protegge lo scrigno'; end if;
    perform public._adv_set(v, 'valle.main', 3);
    insert into public.adv_inventory (user_id, item_id) values (v, 'amuleto_lucciola') on conflict do nothing;
    g := public._adv_gain(v, 30, 25, false, 'lo scrigno delle Rovine di Vetro', gen_random_uuid()); msg := 'quest:3';
  elsif p_kind = 'gate' then
    if q < 4 then raise exception 'La Porta è chiusa da un sigillo antico'; end if;
    if q > 4 then msg := 'talk';
    else perform public._adv_set(v, 'valle.main', 5); insert into public.adv_titles values (v, 'Custode della Valle', 50) on conflict do nothing;
      update public.adv_heroes set title = 'Custode della Valle' where user_id = v and (title is null or title = 'Veterano della Guerra degli Eroi');
      g := public._adv_gain(v, 80, 100, false, 'la Porta del Tempio aperta', gen_random_uuid()); msg := 'quest:5'; end if;
  else raise exception 'Evento non valido'; end if;
  return jsonb_build_object('msg', msg, 'gain', g, 'state', public.adv_state());
end $$;

create or replace function public.adv_travel(p_region text) returns jsonb language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['user','organizer','moderator','admin']::public.app_role[]); first boolean := false;
begin
  perform public._adv_create(v);
  if p_region = 'palude' then
    if public._adv_get(v, 'valle.main') < 5 then raise exception 'La Porta del Tempio è ancora chiusa'; end if;
    first := public._adv_get(v, 'palude.arrived') = 0; perform public._adv_set(v, 'palude.arrived', 1);
    update public.adv_heroes set region = 'palude', pos_x = 22, pos_y = 31, updated_at = now() where user_id = v;
  elsif p_region = 'valle' then
    update public.adv_heroes set region = 'valle', pos_x = 14.5, pos_y = 3, updated_at = now() where user_id = v;
  else raise exception 'Regione non valida'; end if;
  update public.adv_battles set status = 'fled', closed_at = clock_timestamp() where user_id = v and status = 'open';
  return jsonb_build_object('first', first, 'state', public.adv_state());
end $$;

create or replace function public.adv_battle_start(p_foe text) returns jsonb language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['user','organizer','moderator','admin']::public.app_role[]); f jsonb := public._adv_foe(p_foe); b public.adv_battles%rowtype;
begin
  perform public._adv_create(v);
  if f is null then raise exception 'Nemico sconosciuto'; end if;
  if (select region from public.adv_heroes where user_id = v) = 'palude' then
    if p_foe not in ('toad','will','witch') then raise exception 'Questo nemico non vive nella Palude'; end if;
  elsif p_foe not in ('wisp','slime','guard') then raise exception 'Questo nemico non vive nella Valle'; end if;
  if p_foe = 'guard' and (public._adv_get(v, 'valle.main') <> 2 or public._adv_get(v, 'valle.boss') = 1) then raise exception 'Il Custode di Vetro dorme'; end if;
  if p_foe = 'witch' and (public._adv_get(v, 'palude.main') <> 3) then raise exception 'La capanna della Strega è vuota'; end if;
  perform 1 from public.adv_heroes where user_id = v for update;
  update public.adv_battles set status = 'fled', closed_at = clock_timestamp() where user_id = v and status = 'open';   -- una battaglia alla volta
  insert into public.adv_battles (user_id, foe, foe_hp, foe_max) values (v, p_foe, (f->>'hp')::int, (f->>'hp')::int) returning * into b;
  return jsonb_build_object('id', b.id, 'foe', b.foe, 'foe_hp', b.foe_hp, 'foe_max', b.foe_max) || f;
end $$;

create or replace function public.adv_battle_act(p_battle uuid, p_action text) returns jsonb language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['user','organizer','moderator','admin']::public.app_role[]); b public.adv_battles%rowtype; h public.adv_heroes%rowtype; st jsonb; f jsonb;
  ev jsonb := '[]'::jsonb; d integer; crit boolean; res text := null; g jsonb := null; maxhp integer; maxmp integer; ally integer;
begin
  select * into b from public.adv_battles where id = p_battle and user_id = v for update;
  if not found then raise exception 'Battaglia inesistente'; end if;
  if b.status <> 'open' then raise exception 'La battaglia è già finita'; end if;
  select * into h from public.adv_heroes where user_id = v for update;
  st := public._adv_stats(v); f := public._adv_foe(b.foe); maxhp := (st->>'max_hp')::int; maxmp := (st->>'max_mp')::int; ally := coalesce((st->'ally'->>'bonus')::int, 0);
  h.hp := least(h.hp, maxhp); h.mp := least(h.mp, maxmp);
  if p_action = 'run' then
    if (f->>'boss')::boolean then raise exception 'Non si fugge da un boss'; end if;
    if random() < 0.7 then
      update public.adv_battles set status = 'fled', closed_at = clock_timestamp(), turn = turn + 1 where id = b.id;
      return jsonb_build_object('events', jsonb_build_array(jsonb_build_object('k', 'run', 'ok', true)), 'result', 'fled', 'hero', jsonb_build_object('hp', h.hp, 'mp', h.mp, 'potions', h.potions));
    end if;
    ev := ev || jsonb_build_object('k', 'run', 'ok', false);
  elsif p_action = 'pot' then
    if h.potions < 1 then raise exception 'Non hai pozioni'; end if;
    d := round(maxhp * 0.45); h.hp := least(maxhp, h.hp + d); h.potions := h.potions - 1;
    ev := ev || jsonb_build_object('k', 'heal', 'v', d);
  elsif p_action in ('atk', 'arc') then
    if p_action = 'arc' then
      if h.mp < 4 then raise exception 'Energia insufficiente per la Lama arcana'; end if;
      h.mp := h.mp - 4; crit := false;
      d := greatest(1, round((st->>'atk')::int * 1.8 * (0.85 + random() * 0.3)));
    else
      crit := random() < 0.12;
      d := greatest(1, round((st->>'atk')::int * (0.85 + random() * 0.3) * (case when crit then 1.6 else 1 end) - (f->>'def')::int / 2.0));
    end if;
    b.foe_hp := greatest(0, b.foe_hp - d);
    ev := ev || jsonb_build_object('k', p_action, 'v', d, 'crit', crit);
    if ally > 0 and b.foe_hp > 0 then b.foe_hp := greatest(0, b.foe_hp - ally); ev := ev || jsonb_build_object('k', 'ally', 'v', ally, 'name', st->'ally'->>'name'); end if;
  else raise exception 'Azione non valida'; end if;
  if b.foe_hp <= 0 then
    res := 'won';
  else
    d := greatest(1, round((f->>'atk')::int * (0.85 + random() * 0.3) - (st->>'def')::int / 2.0));
    if b.foe = 'witch' and b.turn % 3 = 2 then d := round(d * 1.6); ev := ev || jsonb_build_object('k', 'curse'); end if;   -- la maledizione della Strega, ogni tre turni
    h.hp := greatest(0, h.hp - d);
    ev := ev || jsonb_build_object('k', 'foe', 'v', d);
    if h.hp <= 0 then res := 'lost'; end if;
  end if;
  update public.adv_battles set foe_hp = b.foe_hp, turn = turn + 1, status = coalesce(res, 'open'), closed_at = case when res is null then null else clock_timestamp() end where id = b.id;
  if res = 'lost' then h.hp := maxhp; h.mp := maxmp;                                                -- svenuto: torna al villaggio della regione, senza perdite
    if h.region = 'palude' then h.pos_x := 23; h.pos_y := 27; else h.pos_x := 14; h.pos_y := 25; end if; end if;
  update public.adv_heroes set hp = h.hp, mp = h.mp, potions = h.potions, pos_x = h.pos_x, pos_y = h.pos_y, updated_at = now() where user_id = v;
  if res = 'won' then
    g := public._adv_gain(v, (f->>'xp')::int, (f->>'bc')::int, true, f->>'name' || ' sconfitto', b.id);
    if b.foe = 'witch' then perform public._adv_set(v, 'palude.main', 4); g := g || jsonb_build_object('quest', 4);
    elsif b.foe = 'will' and public._adv_get(v, 'palude.main') = 2 then
      perform public._adv_set(v, 'palude.shards', public._adv_get(v, 'palude.shards') + 1); g := g || jsonb_build_object('shard', public._adv_get(v, 'palude.shards'));
      if public._adv_get(v, 'palude.shards') >= 3 then perform public._adv_set(v, 'palude.main', 3); g := g || jsonb_build_object('quest', 3); end if;
    elsif b.foe = 'guard' then perform public._adv_set(v, 'valle.boss', 1);
    elsif b.foe = 'wisp' and public._adv_get(v, 'valle.main') = 1 then
      perform public._adv_set(v, 'valle.kills', public._adv_get(v, 'valle.kills') + 1);
      if public._adv_get(v, 'valle.kills') >= 3 then perform public._adv_set(v, 'valle.main', 2); g := g || jsonb_build_object('quest', 2); end if;
    end if;
    update public.adv_heroes set mp = least((st->>'max_mp')::int, mp + 2) where user_id = v;      -- la vittoria ridà un po' di energia
    if b.foe not in ('guard','witch') and random() < 0.2 then update public.adv_heroes set potions = least(99, potions + 1) where user_id = v; g := g || jsonb_build_object('potion', true); end if;
  end if;
  select * into h from public.adv_heroes where user_id = v;
  return jsonb_build_object('events', ev, 'result', res, 'foe_hp', b.foe_hp, 'gain', g, 'hero', jsonb_build_object('hp', h.hp, 'mp', h.mp, 'potions', h.potions, 'level', h.level, 'xp', h.xp, 'need', public._adv_need(h.level)) || public._adv_stats(v));
end $$;

revoke all on function public._adv_ally_look(), public._adv_foe(text), public._adv_stats(uuid) from public, anon, authenticated;
revoke all on function public.adv_state(), public.adv_save_pos(text, numeric, numeric), public.adv_event(text, text), public.adv_battle_start(text),
  public.adv_battle_act(uuid, text), public.adv_travel(text) from public, anon;
grant execute on function public.adv_state(), public.adv_save_pos(text, numeric, numeric), public.adv_event(text, text), public.adv_battle_start(text),
  public.adv_battle_act(uuid, text), public.adv_travel(text) to authenticated;

commit;
