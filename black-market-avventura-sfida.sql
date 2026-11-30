-- =====================================================================
-- MIGRAZIONE 061 — Avventura: battaglie più impegnative. Esegui DOPO la 059 e la 060. Si può rieseguire.
--  1. NEMICI PIÙ FORTI: vita e attacco più alti per tutti; i boss (Custode, Strega) richiedono pozioni o Lama arcana.
--     I primi nemici della Valle restano battibili al livello 1, ma ora fanno male.
--  2. NEMICI CHE CRESCONO CON TE: chi supera il livello pensato per la regione (Valle 6, Palude 12) trova nemici
--     più robusti (+6% vita e +5% attacco per ogni livello in più), così salire di livello aiuta ma non rende tutto banale.
--  3. Un po' più di XP a battaglia, perché le battaglie durano di più. I BC non cambiano (resta il tetto giornaliero).
-- Annulla con black-market-avventura-sfida-down.sql (torna ai valori della 060).
-- =====================================================================
begin;

create or replace function public._adv_foe(p_k text) returns jsonb language sql immutable as $$
  select case p_k
    when 'slime' then '{"name":"Melma dei campi","hp":34,"atk":10,"def":2,"xp":10,"bc":4,"cap":6}'::jsonb
    when 'wisp'  then '{"name":"Spiritello d’ombra","hp":44,"atk":13,"def":3,"xp":16,"bc":6,"cap":6}'::jsonb
    when 'guard' then '{"name":"Custode di Vetro","hp":130,"atk":18,"def":7,"xp":80,"bc":40,"boss":true,"cap":6}'::jsonb
    when 'toad'  then '{"name":"Rospo di torba","hp":90,"atk":26,"def":7,"xp":28,"bc":8,"cap":12}'::jsonb
    when 'will'  then '{"name":"Fuoco fatuo","hp":75,"atk":26,"def":5,"xp":30,"bc":8,"cap":12}'::jsonb
    when 'witch' then '{"name":"Strega del Canneto","hp":240,"atk":28,"def":9,"xp":160,"bc":80,"boss":true,"cap":12}'::jsonb
  end $$;

-- il nemico come lo affronta questo eroe: oltre il livello della regione, +6% vita, +5% attacco e +3% difesa per livello
create or replace function public._adv_foe(p_k text, p_user uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare f jsonb := public._adv_foe(p_k); lv integer; k numeric;
begin
  if f is null then return null; end if;
  select level into lv from public.adv_heroes where user_id = p_user;
  k := greatest(0, coalesce(lv, 1) - (f->>'cap')::int);
  return f || jsonb_build_object('hp', round((f->>'hp')::int * (1 + 0.06 * k)), 'atk', round((f->>'atk')::int * (1 + 0.05 * k)), 'def', round((f->>'def')::int * (1 + 0.03 * k)));
end $$;

create or replace function public.adv_battle_start(p_foe text) returns jsonb language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['user','organizer','moderator','admin']::public.app_role[]); f jsonb := public._adv_foe(p_foe, v); b public.adv_battles%rowtype;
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
  st := public._adv_stats(v); f := public._adv_foe(b.foe, v); maxhp := (st->>'max_hp')::int; maxmp := (st->>'max_mp')::int; ally := coalesce((st->'ally'->>'bonus')::int, 0);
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

revoke all on function public._adv_foe(text), public._adv_foe(text, uuid) from public, anon, authenticated;
revoke all on function public.adv_battle_start(text), public.adv_battle_act(uuid, text) from public, anon;
grant execute on function public.adv_battle_start(text), public.adv_battle_act(uuid, text) to authenticated;

commit;
