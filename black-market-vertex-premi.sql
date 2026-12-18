-- =====================================================================
-- MIGRAZIONE 069: premi di VERTEX. Badge, titoli e cornici, obiettivi stagionali, premi di fine stagione, Albo d'oro, premi fisici.
-- Si può rieseguire. Esegui nel SQL Editor di Supabase dopo la 068 (black-market-run.sql).
--
-- 1. BADGE (vx_badges, vx_awards). Si sbloccano da soli giocando:
--    * RUN: tornei giocati, negozi diversi, vittorie, torneo imbattuto o perfetto, piazzamenti, serie di vittorie, vittorie col dado perso;
--    * sfide: vittorie nelle sfide;
--    * ranghi della stagione: «Templare · Genesi» e così via;
--    * fine stagione: Campione, Podio, Top 10 (per formato), Pioniere per chi ha giocato la prima stagione;
--    * obiettivi: Completista, per chi riscuote tutti gli obiettivi della stagione.
--    Lo staff può assegnarne a mano alcuni speciali e revocare quelli assegnati per errore.
-- 2. TITOLO E CORNICE. Ogni duellante sceglie un badge come titolo sotto il nome e uno come cornice dell'avatar (vx_set_showcase).
-- 3. OBIETTIVI STAGIONALI (vx_objectives). Per esempio «Gioca 3 tornei RUN»: quando lo completi riscuoti i BC.
--    Lo staff li crea dal pannello; quelli senza stagione valgono in ogni stagione.
-- 4. FINE STAGIONE. Quando l'amministratore apre una nuova stagione, prima dell'azzeramento i primi di ogni formato
--    (con almeno season_min_matches partite) entrano nell'Albo d'oro, ricevono BC e il badge della stagione.
-- 5. ALBO D'ORO (vx_hall_v) e RECORD (vx_records).
-- 6. PREMI FISICI (vx_prizes): gadget, box di buste. Lo staff li pubblica, sceglie il vincitore e segna la consegna.
--
-- Garanzie: non tocca partite, Elo o saldi già esistenti.
-- I BC dei premi entrano nel registro contabile con il tipo «vx_reward».
-- Annullamento: black-market-vertex-premi-down.sql. Test (solo su un database di prova vuoto): black-market-vertex-premi-test.sql.
-- =====================================================================
begin;

do $$ begin
  if to_regclass('public.run_matches') is null then
    raise exception 'Prima esegui la migrazione 068 (black-market-run.sql). Non è stato modificato nulla.';
  end if;
end $$;

insert into public.system_settings (key, value_int, description) values
 ('season_min_matches', 5, 'Fine stagione: partite minime (sfide + RUN) per entrare nell''Albo d''oro'),
 ('season_hall_size', 10, 'Fine stagione: quanti duellanti per formato entrano nell''Albo d''oro'),
 ('season_prize_1', 5000, 'Fine stagione: BC al 1º di ogni formato'),
 ('season_prize_2', 3000, 'Fine stagione: BC al 2º di ogni formato'),
 ('season_prize_3', 2000, 'Fine stagione: BC al 3º di ogni formato'),
 ('season_prize_top10', 500, 'Fine stagione: BC dal 4º al 10º di ogni formato')
on conflict (key) do nothing;

-- nuovo tipo di movimento nel registro: premi VERTEX
do $$ declare d text; ks text[]; begin
  select pg_get_constraintdef(oid) into d from pg_constraint where conname = 'ledger_entries_kind_check' and conrelid = 'public.ledger_entries'::regclass;
  select array_agg(distinct m[1]) into ks from regexp_matches(coalesce(d, ''), '([a-z][a-z_]+)', 'g') m where m[1] not in ('check','kind','any','array','text');
  ks := array(select distinct k from unnest(coalesce(ks, '{}') || array['vx_reward'] || coalesce((select array_agg(distinct kind) from public.ledger_entries), '{}')) k order by 1);
  alter table public.ledger_entries drop constraint if exists ledger_entries_kind_check;
  execute format('alter table public.ledger_entries add constraint ledger_entries_kind_check check (kind = any (%L::text[]))', ks);
end $$;
-- nuove notifiche: badge, obiettivi, fine stagione, premi fisici
do $$ declare d text; ks text[]; begin
  select pg_get_constraintdef(oid) into d from pg_constraint where conname = 'notifications_kind_check' and conrelid = 'public.notifications'::regclass;
  select array_agg(distinct m[1]) into ks from regexp_matches(coalesce(d, ''), '([a-z][a-z_]+)', 'g') m where m[1] not in ('check','kind','any','array','text');
  ks := array(select distinct k from unnest(coalesce(ks, '{}') || array['ladder_badge','ladder_objective','ladder_season','ladder_prize'] || coalesce((select array_agg(distinct kind) from public.notifications), '{}')) k order by 1);
  alter table public.notifications drop constraint if exists notifications_kind_check;
  execute format('alter table public.notifications add constraint notifications_kind_check check (kind = any (%L::text[]))', ks);
end $$;

-- ---------- tabelle ----------
create table if not exists public.vx_badges (
  key text primary key check (key ~ '^[a-z0-9_]{2,32}$'),
  name text not null check (char_length(name) between 2 and 40),
  description text not null check (char_length(description) between 2 and 200),
  icon text not null check (char_length(icon) between 1 and 8),
  tier text not null check (tier in ('bronze','silver','gold','diamond','mythic','crown')),
  seasonal boolean not null default false,
  manual boolean not null default false,
  sort integer not null default 0
);
create table if not exists public.vx_awards (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete restrict,
  badge_key text not null references public.vx_badges(key) on delete restrict,
  season integer not null default 0,
  format text not null default '' check (format in ('','Advanced','Edison')),
  meta jsonb,
  awarded_by uuid references public.profiles(id),
  awarded_at timestamptz not null default clock_timestamp(),
  unique (user_id, badge_key, season, format)
);
create index if not exists vx_awards_user on public.vx_awards (user_id);
create table if not exists public.vx_showcase (
  user_id uuid primary key references public.profiles(id) on delete restrict,
  title_award uuid references public.vx_awards(id) on delete set null,
  frame_award uuid references public.vx_awards(id) on delete set null,
  updated_at timestamptz not null default now()
);
create table if not exists public.vx_objectives (
  id uuid primary key default gen_random_uuid(),
  season integer,                                            -- null = vale in ogni stagione
  title text not null check (char_length(title) between 3 and 60),
  description text check (description is null or char_length(description) <= 200),
  metric text not null check (metric in ('run_tournaments','run_matches','run_wins','run_stores','run_undefeated','ladder_matches','ladder_wins','reach_tier')),
  target integer not null check (target between 1 and 1000),
  format text check (format is null or format in ('Advanced','Edison')),
  reward_bc integer not null default 0 check (reward_bc between 0 and 1000000),
  active boolean not null default true,
  sort integer not null default 0,
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.vx_objective_claims (
  objective_id uuid not null references public.vx_objectives(id) on delete restrict,
  user_id uuid not null references public.profiles(id) on delete restrict,
  season integer not null,
  amount integer not null,
  claimed_at timestamptz not null default clock_timestamp(),
  primary key (objective_id, user_id, season)
);
create table if not exists public.vx_hall (
  season integer not null,
  format text not null check (format in ('Advanced','Edison')),
  position integer not null check (position >= 1),
  user_id uuid not null references public.profiles(id) on delete restrict,
  elo integer not null, peak_elo integer, wins integer not null default 0, run_wins integer not null default 0, matches integer not null default 0,
  prize_bc integer not null default 0,
  created_at timestamptz not null default now(),
  primary key (season, format, position)
);
create table if not exists public.vx_prizes (
  id uuid primary key default gen_random_uuid(),
  season integer,
  title text not null check (char_length(title) between 3 and 80),
  description text check (description is null or char_length(description) <= 400),
  icon text not null default '🎁' check (char_length(icon) between 1 and 8),
  kind text not null default 'top' check (kind in ('top','objective','raffle','other')),
  sort integer not null default 0,
  active boolean not null default true,
  winner_id uuid references public.profiles(id),
  winner_note text check (winner_note is null or char_length(winner_note) <= 200),
  delivered_at timestamptz,
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ---------- catalogo dei badge ----------
insert into public.vx_badges (key, name, description, icon, tier, seasonal, manual, sort) values
 ('run_first',    'Primo Torneo',         'Hai registrato il tuo primo torneo RUN.', '🎒', 'bronze', false, false, 10),
 ('run_10',       'Habitué',              '10 tornei RUN registrati.', '🗺️', 'silver', false, false, 11),
 ('run_30',       'Pilastro dei Negozi',  '30 tornei RUN registrati.', '🏛️', 'gold', false, false, 12),
 ('run_100',      'Leggenda dei Tornei',  '100 tornei RUN registrati.', '👑', 'mythic', false, false, 13),
 ('stores_3',     'Giramondo',            'Tornei RUN in 3 negozi diversi.', '🧭', 'silver', false, false, 20),
 ('stores_6',     'Esploratore',          'Tornei RUN in 6 negozi diversi.', '🌍', 'gold', false, false, 21),
 ('run_wins_25',  'Spada Affilata',       '25 partite RUN vinte.', '⚔️', 'silver', false, false, 30),
 ('run_wins_100', 'Lama Leggendaria',     '100 partite RUN vinte.', '🗡️', 'diamond', false, false, 31),
 ('undefeated',   'Imbattuto',            'Un torneo RUN di almeno 4 turni senza sconfitte.', '🛡️', 'gold', false, false, 40),
 ('perfect',      'Perfezione',           'Un torneo RUN di almeno 4 turni vinti tutti 2-0.', '✨', 'diamond', false, false, 41),
 ('top4',         'Top Cut',              'Tra i primi 4 in un torneo di almeno 8 duellanti.', '🎯', 'silver', false, false, 42),
 ('store_king',   'Re del Negozio',       'Primo posto in un torneo di almeno 8 duellanti.', '🏆', 'gold', false, false, 43),
 ('streak_5',     'In Fiamme',            '5 partite RUN vinte di fila.', '🔥', 'silver', false, false, 50),
 ('streak_10',    'Inarrestabile',        '10 partite RUN vinte di fila.', '☄️', 'diamond', false, false, 51),
 ('cold_blood',   'Sangue Freddo',        '10 partite RUN vinte dopo aver perso il lancio del dado.', '🎲', 'gold', false, false, 52),
 ('duel_10',      'Duellante',            '10 sfide vinte.', '⚡', 'bronze', false, false, 60),
 ('duel_50',      'Gladiatore',           '50 sfide vinte.', '💠', 'gold', false, false, 61),
 ('rank_2',       'Paladino',             'Hai raggiunto Paladino in questa stagione.', '🛡️', 'bronze', true, false, 70),
 ('rank_3',       'Templare',             'Hai raggiunto Templare in questa stagione.', '⚜️', 'silver', true, false, 71),
 ('rank_4',       'Sovrano',              'Hai raggiunto Sovrano in questa stagione.', '👑', 'gold', true, false, 72),
 ('rank_5',       'Titano',               'Hai raggiunto Titano in questa stagione.', '🌋', 'diamond', true, false, 73),
 ('rank_6',       'Vertex',               'Hai raggiunto Vertex, il rango più alto, in questa stagione.', '🔺', 'mythic', true, false, 74),
 ('obj_all',      'Completista',          'Hai riscosso tutti gli obiettivi della stagione.', '📜', 'gold', true, false, 80),
 ('season_1',     'Campione',             'Primo in classifica a fine stagione.', '🏆', 'crown', true, false, 90),
 ('season_3',     'Podio',                'Tra i primi 3 a fine stagione.', '🥇', 'mythic', true, false, 91),
 ('season_10',    'Top 10',               'Tra i primi 10 a fine stagione.', '🎖️', 'diamond', true, false, 92),
 ('pioneer',      'Pioniere',             'Hai giocato la prima stagione di VERTEX.', '🚀', 'gold', true, false, 95),
 ('staff_star',   'Stella del Tempio',    'Assegnato dallo staff per un merito speciale.', '🌟', 'mythic', false, true, 100),
 ('event_mvp',    'MVP dell''Evento',     'Assegnato dallo staff al migliore di un evento speciale.', '💎', 'diamond', true, true, 101)
on conflict (key) do update set name = excluded.name, description = excluded.description, icon = excluded.icon, tier = excluded.tier,
  seasonal = excluded.seasonal, manual = excluded.manual, sort = excluded.sort;

-- obiettivi di partenza: valgono in ogni stagione (lo staff li cambia dal pannello)
insert into public.vx_objectives (season, title, description, metric, target, reward_bc, sort)
select null, v.t, v.d, v.m, v.n, v.bc, v.s from (values
  ('Gioca 3 tornei RUN', 'Registra 3 tornei nei negozi in questa stagione.', 'run_tournaments', 3, 500, 1),
  ('Vinci 10 partite RUN', 'Vinci 10 partite BO3 nei tornei RUN.', 'run_wins', 10, 1000, 2),
  ('Giramondo', 'Gioca tornei RUN in 2 negozi diversi.', 'run_stores', 2, 500, 3),
  ('Vinci 5 sfide', 'Vinci 5 sfide contro gli altri duellanti.', 'ladder_wins', 5, 750, 4),
  ('Diventa Templare', 'Raggiungi il rango Templare in un formato.', 'reach_tier', 3, 1500, 5)
) v(t, d, m, n, bc, s)
where not exists (select 1 from public.vx_objectives);

-- ---------- lettura ----------
alter table public.vx_badges enable row level security;
alter table public.vx_awards enable row level security;
alter table public.vx_showcase enable row level security;
alter table public.vx_objectives enable row level security;
alter table public.vx_objective_claims enable row level security;
alter table public.vx_hall enable row level security;
alter table public.vx_prizes enable row level security;
drop policy if exists vx_badges_read on public.vx_badges;
create policy vx_badges_read on public.vx_badges for select to authenticated using (true);
drop policy if exists vx_awards_read on public.vx_awards;
create policy vx_awards_read on public.vx_awards for select to authenticated using (true);
drop policy if exists vx_showcase_read on public.vx_showcase;
create policy vx_showcase_read on public.vx_showcase for select to authenticated using (true);
drop policy if exists vx_objectives_read on public.vx_objectives;
create policy vx_objectives_read on public.vx_objectives for select to authenticated using (active or public.is_admin());
drop policy if exists vx_claims_read on public.vx_objective_claims;
create policy vx_claims_read on public.vx_objective_claims for select to authenticated using (user_id = auth.uid() or public.is_admin());
drop policy if exists vx_hall_read on public.vx_hall;
create policy vx_hall_read on public.vx_hall for select to authenticated using (true);
drop policy if exists vx_prizes_read on public.vx_prizes;
create policy vx_prizes_read on public.vx_prizes for select to authenticated using (active or public._is_staff());
revoke all on public.vx_badges, public.vx_awards, public.vx_showcase, public.vx_objectives, public.vx_objective_claims, public.vx_hall, public.vx_prizes from public, anon, authenticated;
grant select on public.vx_badges, public.vx_awards, public.vx_showcase, public.vx_objectives, public.vx_objective_claims, public.vx_hall, public.vx_prizes to authenticated;

create or replace function public._vx_season() returns integer language sql stable security definer set search_path = public as $$
  select coalesce((select max(number) from public.ladder_seasons), 0) $$;
create or replace function public._vx_since() returns timestamptz language sql stable security definer set search_path = public as $$
  select to_timestamp(coalesce(public._setting('ladder_season_start'), 0)) $$;

create or replace view public.vx_awards_v as
  select a.id, a.user_id, a.badge_key, b.name, b.description, b.icon, b.tier, b.seasonal, b.manual, b.sort, a.season, s.name as season_name, a.format, a.meta, a.awarded_at,
         b.name || case when b.seasonal and s.name is not null then ' · ' || s.name else '' end || case when a.format <> '' then ' ' || a.format else '' end as label
  from public.vx_awards a join public.vx_badges b on b.key = a.badge_key left join public.ladder_seasons s on s.number = a.season;
create or replace view public.vx_showcase_v as
  select p.id as user_id,
         t.label as title, t.tier as title_tier, t.icon as title_icon,
         f.tier as frame_tier, f.badge_key as frame_key,
         (select count(*) from public.vx_awards x where x.user_id = p.id)::integer as badges
  from public.profiles p
  left join public.vx_showcase sc on sc.user_id = p.id
  left join public.vx_awards_v t on t.id = sc.title_award
  left join public.vx_awards_v f on f.id = sc.frame_award
  where exists (select 1 from public.vx_awards x where x.user_id = p.id);
create or replace view public.vx_hall_v as
  select h.season, s.name as season_name, h.format, h.position, h.user_id, p.nickname, h.elo, h.peak_elo, h.wins, h.run_wins, h.matches, h.prize_bc, h.created_at
  from public.vx_hall h join public.profiles p on p.id = h.user_id left join public.ladder_seasons s on s.number = h.season;
revoke all on public.vx_awards_v, public.vx_showcase_v, public.vx_hall_v from public, anon, authenticated;
grant select on public.vx_awards_v, public.vx_showcase_v, public.vx_hall_v to authenticated;

-- ---------- assegnazione dei badge ----------
create or replace function public._vx_award(p_user uuid, p_key text, p_season integer, p_format text, p_meta jsonb, p_by uuid) returns boolean
language plpgsql security definer set search_path = public as $$
declare b public.vx_badges%rowtype; a uuid; sn text;
begin
  select * into b from public.vx_badges where key = p_key;
  if not found then return false; end if;
  insert into public.vx_awards (user_id, badge_key, season, format, meta, awarded_by)
    values (p_user, p_key, case when b.seasonal then coalesce(p_season, public._vx_season()) else 0 end, coalesce(p_format, ''), p_meta, p_by)
    on conflict (user_id, badge_key, season, format) do nothing returning id into a;
  if a is null then return false; end if;
  select name into sn from public.ladder_seasons where number = coalesce(p_season, public._vx_season());
  begin
    perform public._notify(p_user, 'ladder_badge', b.icon || ' Nuovo badge: ' || b.name || case when b.seasonal and sn is not null then ' · ' || sn else '' end,
      b.description || ' Mettilo in vetrina dal tuo profilo.', 'index.html#/profilo', 'vx_award', a);
  exception when others then raise warning 'notifica badge non inviata: %', sqlerrm; end;
  return true;
end $$;

-- conteggi per gli obiettivi (dall'inizio della stagione in corso)
create or replace function public._vx_metric(p_user uuid, p_metric text, p_format text, p_since timestamptz) returns integer
language plpgsql stable security definer set search_path = public as $$
declare n integer := 0;
begin
  if p_metric = 'run_tournaments' then
    select count(*) into n from public.run_tournaments t where t.user_id = p_user and t.status = 'active' and t.created_at >= p_since and (p_format is null or t.format = p_format);
  elsif p_metric in ('run_matches','run_wins') then
    select count(*) into n from public.run_matches m join public.run_tournaments t on t.id = m.tournament_id
     where m.user_id = p_user and m.status = 'active' and t.status = 'active' and m.created_at >= p_since and (p_format is null or m.format = p_format)
       and (p_metric = 'run_matches' or m.result = 'win');
  elsif p_metric = 'run_stores' then
    select count(distinct lower(regexp_replace(btrim(t.store), '\s+', ' ', 'g'))) into n from public.run_tournaments t
     where t.user_id = p_user and t.status = 'active' and t.created_at >= p_since and (p_format is null or t.format = p_format);
  elsif p_metric = 'run_undefeated' then
    select count(*) into n from public.run_tournaments t where t.user_id = p_user and t.status = 'active' and t.created_at >= p_since and (p_format is null or t.format = p_format)
       and (select count(*) from public.run_matches m where m.tournament_id = t.id and m.status = 'active') >= 3
       and not exists (select 1 from public.run_matches m where m.tournament_id = t.id and m.status = 'active' and m.result = 'loss');
  elsif p_metric in ('ladder_matches','ladder_wins') then
    select count(*) into n from public.ladder_matches m
     where m.status = 'closed' and m.kind in ('ladder','both') and m.closed_at >= p_since and (p_format is null or m.format = p_format)
       and ((p_metric = 'ladder_matches' and p_user in (m.challenger_id, m.opponent_id))
         or (m.challenger_id = p_user and m.reported_result = 'challenger') or (m.opponent_id = p_user and m.reported_result = 'opponent'));
  elsif p_metric = 'reach_tier' then
    select coalesce(max(public.ladder_tier(coalesce(r.peak_elo, r.elo))), 1) into n from public.ladder_ratings r where r.user_id = p_user and (p_format is null or r.format = p_format);
  end if;
  return coalesce(n, 0);
end $$;

-- controlla tutti i badge automatici di un duellante e avvisa degli obiettivi completati
create or replace function public._vx_check(p_user uuid) returns integer language plpgsql security definer set search_path = public as $$
declare n integer := 0; nt integer; ns integer; nw integer; st integer; dw integer; lw integer; tp integer; o record; s integer := public._vx_season(); since timestamptz := public._vx_since();
begin
  if p_user is null then return 0; end if;
  select count(*), count(distinct lower(regexp_replace(btrim(store), '\s+', ' ', 'g'))) into nt, ns from public.run_tournaments where user_id = p_user and status = 'active';
  select count(*) filter (where m.result = 'win'), count(*) filter (where m.result = 'win' and m.die_won is false) into nw, dw
    from public.run_matches m join public.run_tournaments t on t.id = m.tournament_id where m.user_id = p_user and m.status = 'active' and t.status = 'active';
  with x as (select m.result, row_number() over (order by m.created_at, m.id) - row_number() over (partition by m.result order by m.created_at, m.id) as g
               from public.run_matches m join public.run_tournaments t on t.id = m.tournament_id where m.user_id = p_user and m.status = 'active' and t.status = 'active')
  select coalesce(max(c), 0) into st from (select count(*) as c from x where result = 'win' group by g) z;
  select count(*) into lw from public.ladder_matches m where m.status = 'closed' and m.kind in ('ladder','both')
     and ((m.challenger_id = p_user and m.reported_result = 'challenger') or (m.opponent_id = p_user and m.reported_result = 'opponent'));
  if nt >= 1 then n := n + public._vx_award(p_user, 'run_first', null, null, null, null)::integer; end if;
  if nt >= 10 then n := n + public._vx_award(p_user, 'run_10', null, null, null, null)::integer; end if;
  if nt >= 30 then n := n + public._vx_award(p_user, 'run_30', null, null, null, null)::integer; end if;
  if nt >= 100 then n := n + public._vx_award(p_user, 'run_100', null, null, null, null)::integer; end if;
  if ns >= 3 then n := n + public._vx_award(p_user, 'stores_3', null, null, null, null)::integer; end if;
  if ns >= 6 then n := n + public._vx_award(p_user, 'stores_6', null, null, null, null)::integer; end if;
  if nw >= 25 then n := n + public._vx_award(p_user, 'run_wins_25', null, null, null, null)::integer; end if;
  if nw >= 100 then n := n + public._vx_award(p_user, 'run_wins_100', null, null, null, null)::integer; end if;
  if st >= 5 then n := n + public._vx_award(p_user, 'streak_5', null, null, null, null)::integer; end if;
  if st >= 10 then n := n + public._vx_award(p_user, 'streak_10', null, null, null, null)::integer; end if;
  if dw >= 10 then n := n + public._vx_award(p_user, 'cold_blood', null, null, null, null)::integer; end if;
  if lw >= 10 then n := n + public._vx_award(p_user, 'duel_10', null, null, null, null)::integer; end if;
  if lw >= 50 then n := n + public._vx_award(p_user, 'duel_50', null, null, null, null)::integer; end if;
  if exists (select 1 from public.run_tournaments t where t.user_id = p_user and t.status = 'active'
               and (select count(*) from public.run_matches m where m.tournament_id = t.id and m.status = 'active') >= 4
               and not exists (select 1 from public.run_matches m where m.tournament_id = t.id and m.status = 'active' and m.result = 'loss')) then
    n := n + public._vx_award(p_user, 'undefeated', null, null, null, null)::integer; end if;
  if exists (select 1 from public.run_tournaments t where t.user_id = p_user and t.status = 'active'
               and (select count(*) from public.run_matches m where m.tournament_id = t.id and m.status = 'active') >= 4
               and not exists (select 1 from public.run_matches m where m.tournament_id = t.id and m.status = 'active' and m.score <> '2-0')) then
    n := n + public._vx_award(p_user, 'perfect', null, null, null, null)::integer; end if;
  if exists (select 1 from public.run_tournaments where user_id = p_user and status = 'active' and placement <= 4 and players >= 8) then
    n := n + public._vx_award(p_user, 'top4', null, null, null, null)::integer; end if;
  if exists (select 1 from public.run_tournaments where user_id = p_user and status = 'active' and placement = 1 and players >= 8) then
    n := n + public._vx_award(p_user, 'store_king', null, null, null, null)::integer; end if;
  -- ranghi raggiunti nella stagione in corso (dal picco dell'Elo)
  if s > 0 then
    select coalesce(max(public.ladder_tier(coalesce(peak_elo, elo))), 1) into tp from public.ladder_ratings where user_id = p_user;
    for i in 2 .. tp loop n := n + public._vx_award(p_user, 'rank_' || i, s, null, null, null)::integer; end loop;
  end if;
  -- obiettivi completati da riscuotere: un avviso per obiettivo e stagione
  for o in select * from public.vx_objectives where active and (season is null or season = s) loop
    if not exists (select 1 from public.vx_objective_claims c where c.objective_id = o.id and c.user_id = p_user and c.season = s)
       and public._vx_metric(p_user, o.metric, o.format, since) >= o.target then
      begin
        perform public._notify(p_user, 'ladder_objective', '🎯 Obiettivo completato: ' || o.title,
          case when o.reward_bc > 0 then format('Riscuoti %s BC dal tuo profilo.', o.reward_bc) else 'Segnalo come fatto dal tuo profilo.' end,
          'index.html#/profilo', 'vx_objective', md5(o.id::text || ':' || s)::uuid);
      exception when others then null; end;
    end if;
  end loop;
  return n;
end $$;

-- i controlli girano dopo ogni partita; un errore nei badge non blocca mai la partita
create or replace function public._trg_vx_run() returns trigger language plpgsql security definer set search_path = public as $$
begin
  begin perform public._vx_check(new.user_id); exception when others then raise warning 'badge non controllati: %', sqlerrm; end;
  return null;
end $$;
drop trigger if exists vx_on_run_match on public.run_matches;
create trigger vx_on_run_match after insert on public.run_matches for each row execute function public._trg_vx_run();
drop trigger if exists vx_on_run_tournament on public.run_tournaments;
create trigger vx_on_run_tournament after insert or update of placement, players on public.run_tournaments for each row execute function public._trg_vx_run();

create or replace function public._trg_vx_ladder() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'closed' and old.status is distinct from 'closed' then
    begin perform public._vx_check(new.challenger_id); perform public._vx_check(new.opponent_id);
    exception when others then raise warning 'badge non controllati: %', sqlerrm; end;
  end if;
  return null;
end $$;
drop trigger if exists vx_on_ladder_close on public.ladder_matches;
create trigger vx_on_ladder_close after update of status on public.ladder_matches for each row execute function public._trg_vx_ladder();

-- ---------- vetrina: titolo e cornice ----------
create or replace function public.vx_set_showcase(p_title uuid, p_frame uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  v := public._need_role(array['user','organizer','admin']::public.app_role[]);
  if p_title is not null and not exists (select 1 from public.vx_awards where id = p_title and user_id = v) then raise exception 'Non hai questo badge'; end if;
  if p_frame is not null and not exists (select 1 from public.vx_awards where id = p_frame and user_id = v) then raise exception 'Non hai questo badge'; end if;
  insert into public.vx_showcase (user_id, title_award, frame_award) values (v, p_title, p_frame)
    on conflict (user_id) do update set title_award = excluded.title_award, frame_award = excluded.frame_award, updated_at = now();
  return (select to_jsonb(s) from public.vx_showcase_v s where s.user_id = v);
end $$;

-- ---------- obiettivi ----------
create or replace function public.vx_objectives_mine() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v uuid := auth.uid(); s integer := public._vx_season(); since timestamptz := public._vx_since();
begin
  if v is null then raise exception 'Accesso richiesto'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'title', o.title, 'description', o.description, 'metric', o.metric, 'target', o.target,
      'format', o.format, 'reward_bc', o.reward_bc, 'season', s, 'progress', public._vx_metric(v, o.metric, o.format, since),
      'claimed', exists (select 1 from public.vx_objective_claims c where c.objective_id = o.id and c.user_id = v and c.season = s)) order by o.sort, o.created_at)
    from public.vx_objectives o where o.active and (o.season is null or o.season = s)), '[]'::jsonb);
end $$;

create or replace function public.vx_objective_claim(p_id uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare v uuid; o public.vx_objectives%rowtype; s integer := public._vx_season(); p integer; bal integer; left_ integer;
begin
  perform public._require_module('ladder');
  v := public._need_role(array['user','organizer','admin']::public.app_role[]);
  if s = 0 then raise exception 'Nessuna stagione in corso'; end if;
  select * into o from public.vx_objectives where id = p_id;
  if not found or not o.active or (o.season is not null and o.season <> s) then raise exception 'Obiettivo non disponibile'; end if;
  perform 1 from public.wallets where user_id = v for update;
  if exists (select 1 from public.vx_objective_claims where objective_id = o.id and user_id = v and season = s) then raise exception 'Obiettivo già riscosso'; end if;
  p := public._vx_metric(v, o.metric, o.format, public._vx_since());
  if p < o.target then raise exception 'Obiettivo non ancora completato (% su %)', p, o.target; end if;
  insert into public.vx_objective_claims (objective_id, user_id, season, amount) values (o.id, v, s, o.reward_bc);
  if o.reward_bc > 0 then
    bal := public._ledger_move(v, o.reward_bc, 'vx_reward', 'vx_objective', o.id, 'vxobj:' || o.id || ':' || s || ':' || v, 'Obiettivo: ' || o.title);
  end if;
  select count(*) into left_ from public.vx_objectives x where x.active and (x.season is null or x.season = s)
    and not exists (select 1 from public.vx_objective_claims c where c.objective_id = x.id and c.user_id = v and c.season = s);
  if left_ = 0 then perform public._vx_award(v, 'obj_all', s, null, null, null); end if;
  perform public._audit(v, 'vx_objective_claim', 'vx_objective', o.id::text, null, jsonb_build_object('season', s, 'amount', o.reward_bc), null);
  return jsonb_build_object('amount', o.reward_bc, 'all_done', left_ = 0, 'balance', (select balance from public.wallets where user_id = v));
end $$;

-- ---------- fine stagione: Albo d'oro, BC e badge ----------
create or replace function public._vx_season_close() returns jsonb language plpgsql security definer set search_path = public as $$
declare s integer := public._vx_season(); f text; r record; pos integer; prize integer; n integer := 0; paid integer := 0; sn text;
        mn integer := coalesce(public._setting('season_min_matches'), 5); hs integer := coalesce(public._setting('season_hall_size'), 10);
begin
  if s = 0 or exists (select 1 from public.vx_hall where season = s) then return jsonb_build_object('season', s, 'skipped', true); end if;
  select name into sn from public.ladder_seasons where number = s;
  foreach f in array array['Advanced','Edison'] loop
    pos := 0;
    for r in
      select x.user_id, x.elo, x.peak_elo, x.wins, x.run_wins, x.wins + x.draws + x.losses + x.run_wins + x.run_draws + x.run_losses as matches
      from public.ladder_ratings x join public.profiles p on p.id = x.user_id
      where x.format = f and not p.suspended and x.wins + x.draws + x.losses + x.run_wins + x.run_draws + x.run_losses >= mn
      order by x.elo desc, x.wins + x.run_wins desc, x.peak_elo desc nulls last, p.nickname
      limit hs
    loop
      pos := pos + 1;
      prize := case pos when 1 then coalesce(public._setting('season_prize_1'), 0) when 2 then coalesce(public._setting('season_prize_2'), 0)
                        when 3 then coalesce(public._setting('season_prize_3'), 0) else coalesce(public._setting('season_prize_top10'), 0) end;
      insert into public.vx_hall (season, format, position, user_id, elo, peak_elo, wins, run_wins, matches, prize_bc)
        values (s, f, pos, r.user_id, r.elo, r.peak_elo, r.wins, r.run_wins, r.matches, prize);
      if prize > 0 then
        perform public._ledger_move(r.user_id, prize, 'vx_reward', 'vx_season', null, 'vxseason:' || s || ':' || f || ':' || r.user_id, format('Fine stagione %s: %sº in %s', coalesce(sn, s::text), pos, f));
        paid := paid + prize;
      end if;
      perform public._vx_award(r.user_id, case when pos = 1 then 'season_1' when pos <= 3 then 'season_3' else 'season_10' end, s, f, jsonb_build_object('position', pos, 'elo', r.elo), null);
      begin
        perform public._notify(r.user_id, 'ladder_season', format('🏆 Stagione %s: %sº in %s', coalesce(sn, s::text), pos, f),
          format('Sei entrato nell''Albo d''oro con %s Elo.%s', r.elo, case when prize > 0 then format(' Premio: %s BC.', prize) else '' end), 'index.html#/albo', 'vx_season', md5(s || ':' || f || ':' || r.user_id)::uuid);
      exception when others then null; end;
      n := n + 1;
    end loop;
  end loop;
  if s = 1 then   -- chi ha giocato la prima stagione resta Pioniere per sempre
    for r in select distinct user_id from public.ladder_ratings where wins + draws + losses + run_wins + run_draws + run_losses > 0 loop
      perform public._vx_award(r.user_id, 'pioneer', 1, null, null, null);
    end loop;
  end if;
  return jsonb_build_object('season', s, 'hall', n, 'paid', paid);
end $$;

create or replace function public._ladder_new_season() returns jsonb language plpgsql security definer set search_path = public as $$
declare st integer := coalesce(public._setting('ladder_start_elo'), 1000); t integer := floor(extract(epoch from now()))::integer;
        nr integer; nk integer; np integer; prev text := coalesce(current_setting('app.vx_quiet', true), ''); hall jsonb;
begin
  hall := public._vx_season_close();                               -- 069: prima dell'azzeramento, premi e Albo d'oro della stagione che finisce
  perform set_config('app.vx_quiet', 'on', true);                 -- niente notifiche «sei sceso di rango» a tutti
  update public.system_settings set value_int = t, updated_at = now() where key = 'ladder_season_start';
  update public.ladder_ratings set elo = st, peak_elo = st, wins = 0, draws = 0, losses = 0, run_wins = 0, run_draws = 0, run_losses = 0, last_match_at = null;
  get diagnostics nr = row_count;
  update public.ladder_ranks set tier = public.ladder_tier(st), points = 0, loss_streak = 0, promotions = 0, updated_at = now();
  get diagnostics nk = row_count;
  update public.ladder_matches set promo = false where promo and status in ('pending','accepted','reported','disputed');
  get diagnostics np = row_count;
  update public.ladder_rank_log set reverted = true where not reverted;
  perform set_config('app.vx_quiet', prev, true);
  return jsonb_build_object('season_start', to_timestamp(t), 'ratings', nr, 'ranks', nk, 'promo_cleared', np, 'hall', hall);
end $$;

-- ---------- record di sempre ----------
create or replace function public.vx_records() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare out jsonb := '[]'::jsonb; r record;
begin
  select h.user_id, h.elo as v, h.format, h.season into r from (
      select user_id, coalesce(peak_elo, elo) as elo, format, season from public.vx_hall
      union all select user_id, coalesce(peak_elo, elo), format, public._vx_season() from public.ladder_ratings) h
    join public.profiles p on p.id = h.user_id where not p.suspended order by h.elo desc limit 1;
  if found then out := out || jsonb_build_object('key', 'peak', 'label', 'Elo più alto mai raggiunto', 'user_id', r.user_id, 'value', r.v, 'detail', r.format); end if;
  select user_id, count(*) as v into r from public.vx_awards where badge_key = 'season_1' group by 1 order by 2 desc, min(awarded_at) limit 1;
  if found then out := out || jsonb_build_object('key', 'titles', 'label', 'Più stagioni vinte', 'user_id', r.user_id, 'value', r.v); end if;
  select user_id, count(*) as v into r from public.run_tournaments where status = 'active' group by 1 order by 2 desc, min(created_at) limit 1;
  if found then out := out || jsonb_build_object('key', 'tournaments', 'label', 'Più tornei RUN', 'user_id', r.user_id, 'value', r.v); end if;
  select m.user_id, count(*) as v into r from public.run_matches m join public.run_tournaments t on t.id = m.tournament_id
   where m.status = 'active' and t.status = 'active' and m.result = 'win' group by 1 order by 2 desc, min(m.created_at) limit 1;
  if found then out := out || jsonb_build_object('key', 'run_wins', 'label', 'Più partite RUN vinte', 'user_id', r.user_id, 'value', r.v); end if;
  select z.user_id, max(z.c) as v into r from (
      select x.user_id, count(*) as c from (
        select m.user_id, m.result, row_number() over (partition by m.user_id order by m.created_at, m.id) - row_number() over (partition by m.user_id, m.result order by m.created_at, m.id) as g
        from public.run_matches m join public.run_tournaments t on t.id = m.tournament_id where m.status = 'active' and t.status = 'active') x
      where x.result = 'win' group by x.user_id, x.g) z group by 1 order by 2 desc limit 1;
  if found then out := out || jsonb_build_object('key', 'streak', 'label', 'Serie di vittorie RUN più lunga', 'user_id', r.user_id, 'value', r.v); end if;
  select user_id, count(distinct lower(regexp_replace(btrim(store), '\s+', ' ', 'g'))) as v into r from public.run_tournaments where status = 'active' group by 1 order by 2 desc limit 1;
  if found then out := out || jsonb_build_object('key', 'stores', 'label', 'Più negozi visitati', 'user_id', r.user_id, 'value', r.v); end if;
  select m.user_id, count(*) as v into r from (
      select challenger_id as user_id from public.ladder_matches where status = 'closed' and kind in ('ladder','both') and reported_result = 'challenger'
      union all select opponent_id from public.ladder_matches where status = 'closed' and kind in ('ladder','both') and reported_result = 'opponent') m group by 1 order by 2 desc limit 1;
  if found then out := out || jsonb_build_object('key', 'duels', 'label', 'Più sfide vinte', 'user_id', r.user_id, 'value', r.v); end if;
  select user_id, count(*) as v into r from public.vx_awards group by 1 order by 2 desc, min(awarded_at) limit 1;
  if found then out := out || jsonb_build_object('key', 'badges', 'label', 'Più badge', 'user_id', r.user_id, 'value', r.v); end if;
  return out;
end $$;

-- ---------- staff: obiettivi, premi fisici, badge speciali ----------
create or replace function public.admin_vx_objective_save(p_id uuid, p_title text, p_description text, p_metric text, p_target integer, p_format text,
  p_reward_bc integer, p_season integer, p_active boolean, p_sort integer, p_reason text) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['admin']::public.app_role[]); o public.vx_objectives%rowtype; id_ uuid;
begin
  if p_reason is null or char_length(btrim(p_reason)) < 5 then raise exception 'Motivazione obbligatoria'; end if;
  if p_metric is null or p_metric not in ('run_tournaments','run_matches','run_wins','run_stores','run_undefeated','ladder_matches','ladder_wins','reach_tier') then raise exception 'Tipo di obiettivo non valido'; end if;
  if p_metric = 'reach_tier' and (p_target < 2 or p_target > 6) then raise exception 'Per un rango il traguardo va da 2 (Paladino) a 6 (Vertex)'; end if;
  if p_format is not null and p_format not in ('Advanced','Edison') then raise exception 'Formato non valido'; end if;
  if p_id is null then
    insert into public.vx_objectives (season, title, description, metric, target, format, reward_bc, active, sort, created_by)
      values (p_season, btrim(p_title), nullif(btrim(coalesce(p_description, '')), ''), p_metric, p_target, p_format, coalesce(p_reward_bc, 0), coalesce(p_active, true), coalesce(p_sort, 0), v)
      returning id into id_;
    perform public._audit(v, 'vx_objective_create', 'vx_objective', id_::text, null, (select to_jsonb(x) from public.vx_objectives x where x.id = id_), btrim(p_reason));
  else
    select * into o from public.vx_objectives where id = p_id for update;
    if not found then raise exception 'Obiettivo non trovato'; end if;
    update public.vx_objectives set season = p_season, title = btrim(p_title), description = nullif(btrim(coalesce(p_description, '')), ''), metric = p_metric, target = p_target,
      format = p_format, reward_bc = coalesce(p_reward_bc, 0), active = coalesce(p_active, true), sort = coalesce(p_sort, 0), updated_at = now() where id = p_id;
    id_ := p_id;
    perform public._audit(v, 'vx_objective_update', 'vx_objective', id_::text, to_jsonb(o), (select to_jsonb(x) from public.vx_objectives x where x.id = id_), btrim(p_reason));
  end if;
  return id_;
end $$;

create or replace function public.admin_vx_prize_save(p_id uuid, p_title text, p_description text, p_icon text, p_kind text, p_season integer, p_sort integer, p_active boolean, p_reason text) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['admin']::public.app_role[]); o public.vx_prizes%rowtype; id_ uuid;
begin
  if p_reason is null or char_length(btrim(p_reason)) < 5 then raise exception 'Motivazione obbligatoria'; end if;
  if p_id is null then
    insert into public.vx_prizes (season, title, description, icon, kind, sort, active, created_by)
      values (p_season, btrim(p_title), nullif(btrim(coalesce(p_description, '')), ''), coalesce(nullif(btrim(coalesce(p_icon, '')), ''), '🎁'), coalesce(p_kind, 'top'), coalesce(p_sort, 0), coalesce(p_active, true), v)
      returning id into id_;
    perform public._audit(v, 'vx_prize_create', 'vx_prize', id_::text, null, (select to_jsonb(x) from public.vx_prizes x where x.id = id_), btrim(p_reason));
  else
    select * into o from public.vx_prizes where id = p_id for update;
    if not found then raise exception 'Premio non trovato'; end if;
    update public.vx_prizes set season = p_season, title = btrim(p_title), description = nullif(btrim(coalesce(p_description, '')), ''), icon = coalesce(nullif(btrim(coalesce(p_icon, '')), ''), '🎁'),
      kind = coalesce(p_kind, 'top'), sort = coalesce(p_sort, 0), active = coalesce(p_active, true), updated_at = now() where id = p_id;
    id_ := p_id;
    perform public._audit(v, 'vx_prize_update', 'vx_prize', id_::text, to_jsonb(o), (select to_jsonb(x) from public.vx_prizes x where x.id = id_), btrim(p_reason));
  end if;
  return id_;
end $$;

create or replace function public.admin_vx_prize_winner(p_id uuid, p_winner uuid, p_note text, p_delivered boolean, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['admin']::public.app_role[]); o public.vx_prizes%rowtype;
begin
  if p_reason is null or char_length(btrim(p_reason)) < 5 then raise exception 'Motivazione obbligatoria'; end if;
  select * into o from public.vx_prizes where id = p_id for update;
  if not found then raise exception 'Premio non trovato'; end if;
  if p_winner is not null and not exists (select 1 from public.profiles where id = p_winner) then raise exception 'Duellante non trovato'; end if;
  update public.vx_prizes set winner_id = p_winner, winner_note = nullif(btrim(coalesce(p_note, '')), ''),
    delivered_at = case when coalesce(p_delivered, false) then coalesce(delivered_at, now()) end, updated_at = now() where id = p_id;
  if p_winner is not null and p_winner is distinct from o.winner_id then
    begin
      perform public._notify(p_winner, 'ladder_prize', o.icon || ' Hai vinto: ' || o.title, 'Lo staff del Tempio ti consegnerà il premio. Complimenti!', 'index.html#/classifica', 'vx_prize', o.id);
    exception when others then null; end;
  end if;
  perform public._audit(v, 'vx_prize_winner', 'vx_prize', p_id::text, to_jsonb(o), (select to_jsonb(x) from public.vx_prizes x where x.id = p_id), btrim(p_reason));
end $$;

create or replace function public.admin_vx_award(p_user uuid, p_key text, p_reason text) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['admin']::public.app_role[]); b public.vx_badges%rowtype; a uuid;
begin
  if p_reason is null or char_length(btrim(p_reason)) < 5 then raise exception 'Motivazione obbligatoria'; end if;
  select * into b from public.vx_badges where key = p_key;
  if not found or not b.manual then raise exception 'Questo badge non si assegna a mano'; end if;
  if not exists (select 1 from public.profiles where id = p_user) then raise exception 'Duellante non trovato'; end if;
  if not public._vx_award(p_user, p_key, null, null, jsonb_build_object('reason', btrim(p_reason)), v) then raise exception 'Ha già questo badge'; end if;
  select id into a from public.vx_awards where user_id = p_user and badge_key = p_key order by awarded_at desc limit 1;
  perform public._audit(v, 'vx_award', 'vx_award', a::text, null, jsonb_build_object('user', p_user, 'badge', p_key), btrim(p_reason));
  return a;
end $$;

create or replace function public.admin_vx_award_revoke(p_award uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['admin']::public.app_role[]); a public.vx_awards%rowtype;
begin
  if p_reason is null or char_length(btrim(p_reason)) < 5 then raise exception 'Motivazione obbligatoria'; end if;
  select * into a from public.vx_awards where id = p_award for update;
  if not found then raise exception 'Badge non trovato'; end if;
  delete from public.vx_awards where id = p_award;
  perform public._audit(v, 'vx_award_revoke', 'vx_award', p_award::text, to_jsonb(a), null, btrim(p_reason));
end $$;

revoke all on function public._vx_award(uuid, text, integer, text, jsonb, uuid), public._vx_metric(uuid, text, text, timestamptz), public._vx_check(uuid),
  public._trg_vx_run(), public._trg_vx_ladder(), public._vx_season_close(), public._ladder_new_season(), public._vx_season(), public._vx_since() from public, anon, authenticated;
revoke all on function public.vx_set_showcase(uuid, uuid), public.vx_objectives_mine(), public.vx_objective_claim(uuid), public.vx_records(),
  public.admin_vx_objective_save(uuid, text, text, text, integer, text, integer, integer, boolean, integer, text),
  public.admin_vx_prize_save(uuid, text, text, text, text, integer, integer, boolean, text), public.admin_vx_prize_winner(uuid, uuid, text, boolean, text),
  public.admin_vx_award(uuid, text, text), public.admin_vx_award_revoke(uuid, text) from public, anon;
grant execute on function public.vx_set_showcase(uuid, uuid), public.vx_objectives_mine(), public.vx_objective_claim(uuid), public.vx_records(),
  public.admin_vx_objective_save(uuid, text, text, text, integer, text, integer, integer, boolean, integer, text),
  public.admin_vx_prize_save(uuid, text, text, text, text, integer, integer, boolean, text), public.admin_vx_prize_winner(uuid, uuid, text, boolean, text),
  public.admin_vx_award(uuid, text, text), public.admin_vx_award_revoke(uuid, text) to authenticated;

-- chi ha già giocato riceve subito i badge che si è guadagnato
select count(*) from (select public._vx_check(id) from public.profiles) z;

commit;
