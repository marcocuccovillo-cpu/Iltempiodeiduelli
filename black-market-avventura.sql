-- =====================================================================================
--  IL TEMPIO DEI DUELLI — Migrazione 059: AVVENTURA (il nuovo gioco di ruolo) — fondamenta
--  Il gioco nuovo che prende il posto della Guerra degli Eroi: una mappa da esplorare, missioni, battaglie a turni.
--  Tutte le regole stanno qui, nel database: il browser mostra e chiede, ma risultati delle battaglie, missioni e premi
--  li decide il server (non si può barare cambiando la pagina). I BC passano dal registro come sempre.
--
--  CONTENUTO (Regione 1 «Valle del Tempio», Capitolo 1 «Il sentiero del Tempio»)
--   Principale: parla con Orfeo → sconfiggi 3 Spiritelli d'ombra → batti il Custode di Vetro e apri lo scrigno → riporta il Sigillo
--               a Orfeo → apri la Porta del Tempio. Secondaria: le 3 erbe lunari di Mira.
--   Nemici della Valle: Spiritello d'ombra, Melma dei campi, Custode di Vetro (boss, solo durante la missione).
--   Il pozzo del villaggio ricarica vita ed energia; ogni vittoria ridà 2 punti di energia; chi sviene torna in piazza senza perdere nulla.
--
--  CONVERSIONE DEI PROGRESSI della Guerra degli Eroi (alla prima apertura dell'Avventura, una volta sola; i dati vecchi NON si toccano):
--   Un vantaggio CONTENUTO sulle statistiche e uno GRANDE sull'aspetto: chi ha giocato tanto si riconosce a colpo d'occhio.
--   * livello di partenza: 1 + log2(livello vecchio + 1) / 2, al massimo 5 (es. 10 → 2, 100 → 4, 600 → 5);
--   * equipaggiamento: spada di ferro e cotta di maglia a chi aveva almeno un oggetto raro; amuleto della lucciola a chi aveva un mitico;
--   * pozioni di partenza: 2 + 1 ogni 20 oggetti posseduti (massimo 6);
--   * compagni dello Stagno → alleati in battaglia (livello 1 + livello vecchio / 20, massimo 5; resta attivo quello che lo era).
--     L'alleato attivo segue l'eroe sulla mappa con il suo aspetto;
--   * aspetto: pelle, capelli e colore dell'armatura vengono dal vecchio eroe; si sbloccano mantelli e ornamenti speciali:
--     Mantello del veterano (tutti i veterani), Mantello dell'esploratore (5+ dungeon), Mantello del cacciatore (boss sconfitti),
--     Aura della Torre (piano 100+), Corona mitica (un oggetto mitico);
--   * titoli: piano massimo della Torre, dungeon completati, boss sconfitti.
--  I BC restano quelli del portafoglio (sono la moneta di tutta l'app).
--
--  BC dalle battaglie: al massimo adv_bc_day (200) al giorno per giocatore; i premi delle missioni sono una volta sola.
--  Impostazioni: adv_enabled (1), adv_bc_day (200). Nuovo tipo di movimento nel registro: adv_reward.
--  Si può rieseguire (catalogo e funzioni si riscrivono; i progressi restano). Annulla con black-market-avventura-down.sql
--  Da eseguire DOPO tutte le migrazioni precedenti (anche se la Guerra degli Eroi non c'è: la conversione allora non fa nulla).
-- =====================================================================================
begin;

insert into public.system_settings (key, value_int, description) values
 ('adv_enabled', 1, 'Avventura: 1 = gioco aperto, 0 = chiuso'),
 ('adv_bc_day', 200, 'Avventura: BC massimi al giorno guadagnati combattendo (le missioni pagano a parte, una volta sola)')
on conflict (key) do nothing;

do $$
declare d text; kinds text[];
begin
  select pg_get_constraintdef(oid) into d from pg_constraint where conrelid = 'public.ledger_entries'::regclass and conname = 'ledger_entries_kind_check';
  if d is null then raise exception 'Vincolo ledger_entries_kind_check non trovato'; end if;
  select array_agg(m[1]) into kinds from regexp_matches(d, '''([^'']+)''', 'g') as m;
  if not ('adv_reward' = any (kinds)) then kinds := kinds || 'adv_reward'::text; end if;
  alter table public.ledger_entries drop constraint ledger_entries_kind_check;
  execute 'alter table public.ledger_entries add constraint ledger_entries_kind_check check (kind in ('
    || (select string_agg(quote_literal(x), ',') from unnest(kinds) as x) || '))';
end $$;

-- ---------- tabelle (chiuse al browser: si passa solo dalle funzioni) ----------
create table if not exists public.adv_heroes (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  level integer not null default 1 check (level between 1 and 99),
  xp integer not null default 0 check (xp >= 0),
  hp integer not null check (hp >= 0),
  mp integer not null check (mp >= 0),
  potions integer not null default 2 check (potions between 0 and 99),
  region text not null default 'valle',
  pos_x numeric not null default 14, pos_y numeric not null default 25,
  title text,
  converted jsonb,                                         -- cosa è arrivato dalla Guerra degli Eroi (per mostrarlo una volta)
  look jsonb not null default '{"skin":0,"hair":0,"body":0,"cape":"viola","aura":false,"crown":false}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.adv_progress (          -- contatori e passi delle missioni, chiave → valore
  user_id uuid not null references public.profiles(id) on delete cascade,
  key text not null check (char_length(key) <= 60),
  val integer not null default 0,
  updated_at timestamptz not null default now(),
  primary key (user_id, key)
);
create table if not exists public.adv_items (
  id text primary key,
  name text not null,
  slot text not null check (slot in ('weapon','armor','charm')),
  rarity text not null check (rarity in ('comune','non_comune','raro','epico','leggendario')),
  atk integer not null default 0, def integer not null default 0, hp integer not null default 0, mp integer not null default 0,
  descr text
);
create table if not exists public.adv_inventory (
  user_id uuid not null references public.profiles(id) on delete cascade,
  item_id text not null references public.adv_items(id),
  equipped boolean not null default false,
  acquired_at timestamptz not null default now(),
  primary key (user_id, item_id)
);
create table if not exists public.adv_allies (
  user_id uuid not null references public.profiles(id) on delete cascade,
  ally_id text not null,
  name text not null,
  level integer not null default 1 check (level between 1 and 99),
  active boolean not null default false,
  primary key (user_id, ally_id)
);
alter table public.adv_heroes add column if not exists look jsonb not null default '{"skin":0,"hair":0,"body":0,"cape":"viola","aura":false,"crown":false}'::jsonb;
create table if not exists public.adv_looks (             -- mantelli e ornamenti sbloccati (quelli di base sono di tutti)
  user_id uuid not null references public.profiles(id) on delete cascade,
  look_id text not null check (look_id in ('mantello_veterano','mantello_esploratore','mantello_cacciatore','aura_torre','corona_mitica')),
  primary key (user_id, look_id)
);
create table if not exists public.adv_titles (
  user_id uuid not null references public.profiles(id) on delete cascade,
  title text not null,
  rank integer not null default 0,
  primary key (user_id, title)
);
create table if not exists public.adv_battles (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  foe text not null,
  foe_hp integer not null, foe_max integer not null,
  turn integer not null default 0,
  status text not null default 'open' check (status in ('open','won','lost','fled')),
  created_at timestamptz not null default clock_timestamp(),
  closed_at timestamptz
);
create index if not exists adv_battles_user_idx on public.adv_battles (user_id, created_at desc);
create table if not exists public.adv_bc_days (           -- BC guadagnati combattendo, per giorno (limite giornaliero)
  user_id uuid not null references public.profiles(id) on delete cascade,
  day date not null,
  bc integer not null default 0,
  primary key (user_id, day)
);
alter table public.adv_heroes enable row level security;
alter table public.adv_progress enable row level security;
alter table public.adv_items enable row level security;
alter table public.adv_inventory enable row level security;
alter table public.adv_allies enable row level security;
alter table public.adv_titles enable row level security;
alter table public.adv_looks enable row level security;
alter table public.adv_battles enable row level security;
alter table public.adv_bc_days enable row level security;
revoke all on public.adv_heroes, public.adv_progress, public.adv_items, public.adv_inventory, public.adv_allies, public.adv_titles, public.adv_looks, public.adv_battles, public.adv_bc_days
  from public, anon, authenticated;

-- ---------- catalogo ----------
insert into public.adv_items (id, name, slot, rarity, atk, def, hp, mp, descr) values
 ('spada_legno',     'Spada di legno',        'weapon', 'comune',      2, 0, 0, 0, 'La prima lama di ogni eroe della Valle.'),
 ('spada_ferro',     'Spada di ferro',        'weapon', 'non_comune',  4, 0, 0, 0, 'Forgiata nel villaggio, solida e affidabile.'),
 ('lama_runica',     'Lama runica',           'weapon', 'raro',        7, 0, 0, 2, 'Le rune lungo il filo brillano quando colpisce.'),
 ('lama_tempio',     'Lama del Tempio',       'weapon', 'epico',      11, 0, 0, 4, 'Un dono degli antichi custodi ai veterani.'),
 ('tunica',          'Tunica da viaggio',     'armor',  'comune',      0, 1, 10, 0, 'Leggera, per camminare a lungo.'),
 ('cotta',           'Cotta di maglia',       'armor',  'non_comune',  0, 3, 20, 0, 'Anelli di ferro intrecciati.'),
 ('armatura_runica', 'Armatura runica',       'armor',  'raro',        0, 5, 35, 0, 'Assorbe parte della magia delle ombre.'),
 ('armatura_tempio', 'Armatura del Tempio',   'armor',  'epico',       0, 8, 50, 2, 'Indossata dai difensori della Porta.'),
 ('amuleto_lucciola','Amuleto della lucciola','charm',  'non_comune',  0, 0, 0, 4, 'Una lucciola che non si spegne mai.'),
 ('amuleto_tempio',  'Amuleto del Tempio',    'charm',  'leggendario', 3, 3, 15, 6, 'Riconosce chi ha già combattuto per il Tempio.')
on conflict (id) do update set name = excluded.name, slot = excluded.slot, rarity = excluded.rarity, atk = excluded.atk, def = excluded.def, hp = excluded.hp, mp = excluded.mp, descr = excluded.descr;

-- nemici: {nome, pv, attacco, difesa, xp, bc, boss}
create or replace function public._adv_foe(p_k text) returns jsonb language sql immutable as $$
  select case p_k
    when 'wisp'  then '{"name":"Spiritello d’ombra","hp":24,"atk":7,"def":2,"xp":14,"bc":6}'::jsonb
    when 'slime' then '{"name":"Melma dei campi","hp":18,"atk":5,"def":1,"xp":9,"bc":4}'::jsonb
    when 'guard' then '{"name":"Custode di Vetro","hp":70,"atk":11,"def":4,"xp":60,"bc":40,"boss":true}'::jsonb
  end $$;

-- ---------- regole comuni ----------
create or replace function public._adv_need(p_level integer) returns integer language sql immutable as $$ select 30 + 25 * p_level $$;
create or replace function public._adv_get(p_user uuid, p_key text) returns integer language sql stable security definer set search_path = public as $$
  select coalesce((select val from public.adv_progress where user_id = p_user and key = p_key), 0) $$;
create or replace function public._adv_set(p_user uuid, p_key text, p_val integer) returns void language sql security definer set search_path = public as $$
  insert into public.adv_progress (user_id, key, val) values (p_user, p_key, p_val)
    on conflict (user_id, key) do update set val = excluded.val, updated_at = now() $$;

-- statistiche dell'eroe: base per livello + equipaggiamento; l'alleato attivo aggiunge danno a ogni attacco
create or replace function public._adv_stats(p_user uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'max_hp', 50 + 10 * h.level + coalesce(sum(i.hp), 0), 'max_mp', 10 + 2 * h.level + coalesce(sum(i.mp), 0),
    'atk', 8 + 2 * h.level + coalesce(sum(i.atk), 0), 'def', 2 + h.level + coalesce(sum(i.def), 0),
    'ally', (select jsonb_build_object('id', a.ally_id, 'name', a.name, 'level', a.level, 'bonus', 1 + a.level) from public.adv_allies a where a.user_id = p_user and a.active limit 1))
  from public.adv_heroes h left join public.adv_inventory v on v.user_id = h.user_id and v.equipped left join public.adv_items i on i.id = v.item_id
  where h.user_id = p_user group by h.user_id, h.level $$;

-- esperienza e BC (i BC del combattimento rispettano il limite giornaliero)
create or replace function public._adv_gain(p_user uuid, p_xp integer, p_bc integer, p_from_battle boolean, p_memo text, p_ref uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare h public.adv_heroes%rowtype; up integer := 0; v_bc integer := greatest(0, coalesce(p_bc, 0)); cap integer := coalesce(public._setting('adv_bc_day'), 200);
  today date := (now() at time zone 'Europe/Rome')::date; got integer; st jsonb;
begin
  select * into h from public.adv_heroes where user_id = p_user for update;
  h.xp := h.xp + greatest(0, coalesce(p_xp, 0));
  while h.xp >= public._adv_need(h.level) and h.level < 99 loop h.xp := h.xp - public._adv_need(h.level); h.level := h.level + 1; up := up + 1; end loop;
  update public.adv_heroes set level = h.level, xp = h.xp, updated_at = now() where user_id = p_user;
  if up > 0 then st := public._adv_stats(p_user); update public.adv_heroes set hp = (st->>'max_hp')::int, mp = (st->>'max_mp')::int where user_id = p_user; end if;
  if v_bc > 0 and p_from_battle then
    insert into public.adv_bc_days (user_id, day, bc) values (p_user, today, 0) on conflict do nothing;
    select d.bc into got from public.adv_bc_days d where d.user_id = p_user and d.day = today for update;
    v_bc := least(v_bc, greatest(0, cap - got));
    update public.adv_bc_days d set bc = d.bc + v_bc where d.user_id = p_user and d.day = today;
  end if;
  if v_bc > 0 then perform public._ledger_move(p_user, v_bc, 'adv_reward', 'adv', p_ref, 'adv:' || coalesce(p_ref::text, gen_random_uuid()::text), left('Avventura: ' || p_memo, 140)); end if;
  return jsonb_build_object('xp', greatest(0, coalesce(p_xp, 0)), 'bc', v_bc, 'levels', up, 'level', h.level);
end $$;

-- ---------- conversione dalla Guerra degli Eroi (una volta sola, alla nascita dell'eroe nuovo) ----------
create or replace function public._adv_create(p_user uuid) returns void language plpgsql security definer set search_path = public as $$
declare lvl integer := 1; old_lvl integer; nitems integer := 0; maxr integer; mythic boolean := false; conv jsonb := '{}'::jsonb; geared boolean := false;
  st jsonb; r record; floor_ integer := 0; dung integer := 0; boss integer := 0; ol jsonb; lk jsonb := '{"skin":0,"hair":0,"body":0,"cape":"viola","aura":false,"crown":false}';
begin
  if exists (select 1 from public.adv_heroes where user_id = p_user) then return; end if;
  if to_regclass('public.game_heroes') is not null then
    execute 'select level, bosses_beaten from public.game_heroes where user_id = $1' into old_lvl, boss using p_user;
  end if;
  if old_lvl is not null then
    lvl := least(5, 1 + floor(ln(old_lvl + 1) / ln(2) / 2)::int);
    if to_regclass('public.game_inventory') is not null then
      execute $q$select count(*)::int, max(case i.rarity when 'mitico' then 6 when 'leggendario' then 5 when 'epico' then 4 when 'raro' then 3 when 'non_comune' then 2 else 1 end),
                        coalesce(bool_or(i.rarity = 'mitico'), false)
                   from public.game_inventory v join public.game_items i on i.id = v.item_id where v.user_id = $1$q$ into nitems, maxr, mythic using p_user;
      geared := coalesce(maxr, 0) >= 3;
    end if;
    if to_regclass('public.game_tower') is not null then
      execute 'select greatest(best_floor, coalesce((to_jsonb(t)->>''record_floor'')::int, 0)) from public.game_tower t where user_id = $1' into floor_ using p_user;
    end if;
    if to_regclass('public.game_dungeon_progress') is not null then
      execute 'select count(*)::int from public.game_dungeon_progress where user_id = $1 and clears > 0' into dung using p_user;
    end if;
    if to_regclass('public.game_hero_looks') is not null then
      execute 'select look from public.game_hero_looks where user_id = $1' into ol using p_user;
      if ol is not null then
        lk := lk || jsonb_build_object('skin', least(5, greatest(0, coalesce((ol->>'skin')::int, 0))), 'hair', least(7, greatest(0, coalesce((ol->>'hair')::int, 0))),
                                       'body', least(7, greatest(0, coalesce((ol->>'armor')::int, 0))));
      end if;
    end if;
    floor_ := coalesce(floor_, 0); dung := coalesce(dung, 0); boss := coalesce(boss, 0);
    lk := lk || jsonb_build_object('cape', 'mantello_veterano', 'aura', floor_ >= 100, 'crown', mythic);
    conv := jsonb_build_object('old_level', old_lvl, 'items', coalesce(nitems, 0), 'gear', geared, 'mythic', mythic, 'floor', floor_, 'dungeons', dung, 'bosses', boss);
  end if;
  insert into public.adv_heroes (user_id, level, hp, mp, potions, converted, look)
    values (p_user, lvl, 1, 1, least(6, 2 + coalesce(nitems, 0) / 20), case when old_lvl is null then null else conv end, lk);
  insert into public.adv_inventory (user_id, item_id, equipped) values (p_user, 'spada_legno', not geared), (p_user, 'tunica', not geared) on conflict do nothing;
  if geared then insert into public.adv_inventory (user_id, item_id, equipped) values (p_user, 'spada_ferro', true), (p_user, 'cotta', true) on conflict do nothing; end if;
  if mythic then insert into public.adv_inventory (user_id, item_id, equipped) values (p_user, 'amuleto_lucciola', true) on conflict do nothing; end if;
  if old_lvl is not null then
    -- compagni dello Stagno → alleati (aspetto compreso: l'id è quello del compagno)
    if to_regclass('public.game_hero_pets') is not null then
      for r in execute 'select hp.pet_id, p.name, hp.level, hp.active from public.game_hero_pets hp join public.game_pets p on p.id = hp.pet_id where hp.user_id = $1' using p_user loop
        insert into public.adv_allies (user_id, ally_id, name, level, active) values (p_user, r.pet_id, r.name, least(5, 1 + r.level / 20), r.active) on conflict do nothing;
      end loop;
      if not exists (select 1 from public.adv_allies where user_id = p_user and active) then
        update public.adv_allies set active = true where user_id = p_user and ally_id = (select ally_id from public.adv_allies where user_id = p_user order by level desc, ally_id limit 1);
      end if;
    end if;
    -- ornamenti sbloccati
    insert into public.adv_looks values (p_user, 'mantello_veterano') on conflict do nothing;
    if dung >= 5 then insert into public.adv_looks values (p_user, 'mantello_esploratore') on conflict do nothing; end if;
    if boss >= 1 then insert into public.adv_looks values (p_user, 'mantello_cacciatore') on conflict do nothing; end if;
    if floor_ >= 100 then insert into public.adv_looks values (p_user, 'aura_torre') on conflict do nothing; end if;
    if mythic then insert into public.adv_looks values (p_user, 'corona_mitica') on conflict do nothing; end if;
    -- titoli dai traguardi passati
    if floor_ >= 10 then insert into public.adv_titles values (p_user, 'Scalatore della Torre · piano ' || floor_, 10 + floor_) on conflict do nothing; end if;
    if dung >= 5 then insert into public.adv_titles values (p_user, 'Esploratore di ' || dung || ' dungeon', dung) on conflict do nothing; end if;
    if boss >= 1 then insert into public.adv_titles values (p_user, 'Cacciatore di boss', 5 + boss) on conflict do nothing; end if;
    insert into public.adv_titles values (p_user, 'Veterano della Guerra degli Eroi', 1) on conflict do nothing;
    update public.adv_heroes set title = (select title from public.adv_titles where user_id = p_user order by rank desc limit 1) where user_id = p_user;
  end if;
  st := public._adv_stats(p_user);
  update public.adv_heroes set hp = (st->>'max_hp')::int, mp = (st->>'max_mp')::int where user_id = p_user;
end $$;

-- ---------- stato completo per la pagina ----------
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
    'allies', coalesce((select jsonb_agg(jsonb_build_object('id', ally_id, 'name', name, 'level', level, 'active', active) order by active desc, level desc, name) from public.adv_allies where user_id = v), '[]'::jsonb),
    'titles', coalesce((select jsonb_agg(title order by rank desc) from public.adv_titles where user_id = v), '[]'::jsonb),
    'look', h.look, 'looks', coalesce((select jsonb_agg(look_id order by look_id) from public.adv_looks where user_id = v), '[]'::jsonb),
    'bc_today', coalesce((select bc from public.adv_bc_days where user_id = v and day = (now() at time zone 'Europe/Rome')::date), 0), 'bc_day', coalesce(public._setting('adv_bc_day'), 200),
    'battle', (select jsonb_build_object('id', b.id, 'foe', b.foe, 'foe_hp', b.foe_hp, 'foe_max', b.foe_max) || public._adv_foe(b.foe) from public.adv_battles b where b.user_id = v and b.status = 'open' order by created_at desc limit 1));
end $$;

create or replace function public.adv_save_pos(p_region text, p_x numeric, p_y numeric) returns void language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['user','organizer','moderator','admin']::public.app_role[]);
begin
  if p_region not in ('valle') then raise exception 'Regione non valida'; end if;
  update public.adv_heroes set region = p_region, pos_x = greatest(0, least(43, p_x)), pos_y = greatest(0, least(33, p_y)), updated_at = now() where user_id = v;
end $$;

create or replace function public.adv_equip(p_item text) returns jsonb language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['user','organizer','moderator','admin']::public.app_role[]); sl text; st jsonb;
begin
  select i.slot into sl from public.adv_inventory x join public.adv_items i on i.id = x.item_id where x.user_id = v and x.item_id = p_item;
  if sl is null then raise exception 'Non hai questo oggetto'; end if;
  update public.adv_inventory x set equipped = (x.item_id = p_item) from public.adv_items i where i.id = x.item_id and x.user_id = v and i.slot = sl;
  st := public._adv_stats(v);
  update public.adv_heroes set hp = least(hp, (st->>'max_hp')::int), mp = least(mp, (st->>'max_mp')::int) where user_id = v;
  return st;
end $$;

create or replace function public.adv_set_ally(p_ally text) returns jsonb language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['user','organizer','moderator','admin']::public.app_role[]);
begin
  if p_ally is not null and not exists (select 1 from public.adv_allies where user_id = v and ally_id = p_ally) then raise exception 'Alleato inesistente'; end if;
  update public.adv_allies set active = (ally_id = p_ally) where user_id = v;
  return public._adv_stats(v);
end $$;

-- aspetto: pelle (0–5), capelli (0–7), armatura (0–7), mantello (di base o sbloccato), aura e corona solo se sbloccate
create or replace function public.adv_set_look(p_look jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['user','organizer','moderator','admin']::public.app_role[]); cur jsonb; c text; mine text[];
begin
  if p_look is null or jsonb_typeof(p_look) <> 'object' then raise exception 'Aspetto non valido'; end if;
  select look into cur from public.adv_heroes where user_id = v for update;
  if cur is null then raise exception 'Apri prima l''Avventura'; end if;
  select coalesce(array_agg(look_id), '{}') into mine from public.adv_looks where user_id = v;
  if p_look ? 'skin' then cur := cur || jsonb_build_object('skin', least(5, greatest(0, (p_look->>'skin')::int))); end if;
  if p_look ? 'hair' then cur := cur || jsonb_build_object('hair', least(7, greatest(0, (p_look->>'hair')::int))); end if;
  if p_look ? 'body' then cur := cur || jsonb_build_object('body', least(7, greatest(0, (p_look->>'body')::int))); end if;
  if p_look ? 'cape' then c := p_look->>'cape';
    if c not in ('viola','smeraldo','cremisi','notte') and not (c = any (mine)) then raise exception 'Mantello non sbloccato'; end if;
    cur := cur || jsonb_build_object('cape', c); end if;
  if p_look ? 'aura' then if (p_look->>'aura')::boolean and not ('aura_torre' = any (mine)) then raise exception 'Aura non sbloccata'; end if; cur := cur || jsonb_build_object('aura', (p_look->>'aura')::boolean); end if;
  if p_look ? 'crown' then if (p_look->>'crown')::boolean and not ('corona_mitica' = any (mine)) then raise exception 'Corona non sbloccata'; end if; cur := cur || jsonb_build_object('crown', (p_look->>'crown')::boolean); end if;
  update public.adv_heroes set look = cur, updated_at = now() where user_id = v;
  return cur;
end $$;
create or replace function public.adv_set_title(p_title text) returns void language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['user','organizer','moderator','admin']::public.app_role[]);
begin
  if p_title is not null and not exists (select 1 from public.adv_titles where user_id = v and title = p_title) then raise exception 'Titolo non posseduto'; end if;
  update public.adv_heroes set title = p_title where user_id = v;
end $$;

-- ---------- missioni: ogni evento della mappa passa da qui, nell'ordine giusto ----------
create or replace function public.adv_event(p_kind text, p_ref text default null) returns jsonb language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['user','organizer','moderator','admin']::public.app_role[]); q integer; side integer; g jsonb := null; msg text; n integer;
begin
  perform public._adv_create(v);
  perform 1 from public.adv_heroes where user_id = v for update;                         -- un evento alla volta
  q := public._adv_get(v, 'valle.main'); side := public._adv_get(v, 'valle.mira');
  if p_kind = 'talk' and p_ref = 'orfeo' then
    if q = 0 then perform public._adv_set(v, 'valle.main', 1); msg := 'quest:1';
    elsif q = 3 then perform public._adv_set(v, 'valle.main', 4); g := public._adv_gain(v, 40, 30, false, 'il Sigillo riportato a Orfeo', gen_random_uuid()); msg := 'quest:4';
    else msg := 'talk'; end if;
  elsif p_kind = 'talk' and p_ref = 'mira' then
    if side = 0 then perform public._adv_set(v, 'valle.mira', 1); msg := 'side:1';
    elsif side = 2 then perform public._adv_set(v, 'valle.mira', 3); update public.adv_heroes set potions = least(99, potions + 3) where user_id = v;
      g := public._adv_gain(v, 25, 40, false, 'le erbe lunari di Mira', gen_random_uuid()); msg := 'side:3';
    else msg := 'talk'; end if;
  elsif p_kind = 'talk' and p_ref = 'talia' then msg := 'talk';
  elsif p_kind = 'well' then                                                              -- il pozzo del villaggio: vita ed energia al massimo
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

-- ---------- battaglie a turni, calcolate qui ----------
create or replace function public.adv_battle_start(p_foe text) returns jsonb language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['user','organizer','moderator','admin']::public.app_role[]); f jsonb := public._adv_foe(p_foe); b public.adv_battles%rowtype;
begin
  perform public._adv_create(v);
  if f is null then raise exception 'Nemico sconosciuto'; end if;
  if p_foe = 'guard' and (public._adv_get(v, 'valle.main') <> 2 or public._adv_get(v, 'valle.boss') = 1) then raise exception 'Il Custode di Vetro dorme'; end if;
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
    h.hp := greatest(0, h.hp - d);
    ev := ev || jsonb_build_object('k', 'foe', 'v', d);
    if h.hp <= 0 then res := 'lost'; end if;
  end if;
  update public.adv_battles set foe_hp = b.foe_hp, turn = turn + 1, status = coalesce(res, 'open'), closed_at = case when res is null then null else clock_timestamp() end where id = b.id;
  if res = 'lost' then h.hp := maxhp; h.mp := maxmp; h.pos_x := 14; h.pos_y := 25; end if;           -- svenuto: Orfeo lo riporta in piazza, senza perdite
  update public.adv_heroes set hp = h.hp, mp = h.mp, potions = h.potions, pos_x = h.pos_x, pos_y = h.pos_y, updated_at = now() where user_id = v;
  if res = 'won' then
    g := public._adv_gain(v, (f->>'xp')::int, (f->>'bc')::int, true, f->>'name' || ' sconfitto', b.id);
    if b.foe = 'guard' then perform public._adv_set(v, 'valle.boss', 1);
    elsif b.foe = 'wisp' and public._adv_get(v, 'valle.main') = 1 then
      perform public._adv_set(v, 'valle.kills', public._adv_get(v, 'valle.kills') + 1);
      if public._adv_get(v, 'valle.kills') >= 3 then perform public._adv_set(v, 'valle.main', 2); g := g || jsonb_build_object('quest', 2); end if;
    end if;
    update public.adv_heroes set mp = least((st->>'max_mp')::int, mp + 2) where user_id = v;      -- la vittoria ridà un po' di energia
    if b.foe <> 'guard' and random() < 0.2 then update public.adv_heroes set potions = least(99, potions + 1) where user_id = v; g := g || jsonb_build_object('potion', true); end if;
  end if;
  select * into h from public.adv_heroes where user_id = v;
  return jsonb_build_object('events', ev, 'result', res, 'foe_hp', b.foe_hp, 'gain', g, 'hero', jsonb_build_object('hp', h.hp, 'mp', h.mp, 'potions', h.potions, 'level', h.level, 'xp', h.xp, 'need', public._adv_need(h.level)) || public._adv_stats(v));
end $$;

-- ---------- permessi ----------
revoke all on function public._adv_foe(text), public._adv_need(integer), public._adv_get(uuid, text), public._adv_set(uuid, text, integer), public._adv_stats(uuid),
  public._adv_gain(uuid, integer, integer, boolean, text, uuid), public._adv_create(uuid) from public, anon, authenticated;
revoke all on function public.adv_state(), public.adv_save_pos(text, numeric, numeric), public.adv_equip(text), public.adv_set_ally(text), public.adv_event(text, text),
  public.adv_battle_start(text), public.adv_battle_act(uuid, text), public.adv_set_look(jsonb), public.adv_set_title(text) from public, anon;
grant execute on function public.adv_state(), public.adv_save_pos(text, numeric, numeric), public.adv_equip(text), public.adv_set_ally(text), public.adv_event(text, text),
  public.adv_battle_start(text), public.adv_battle_act(uuid, text), public.adv_set_look(jsonb), public.adv_set_title(text) to authenticated;

commit;
