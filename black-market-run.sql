-- =====================================================================
-- MIGRAZIONE 068: RUN (registro dei tornei) ed Elo visibile a fasce. Si può rieseguire.
-- Esegui nel SQL Editor di Supabase dopo tutte le migrazioni precedenti (l'ultima è la 067, black-market-ladder-stagioni-nomi.sql).
--
-- 1. ELO VISIBILE, I RANGHI SONO FASCE DI ELO (una classifica per formato).
--    Sentinella sotto 1100, Paladino da 1100, Templare da 1200, Sovrano da 1300, Titano da 1450, Vertex da 1600.
--    Le soglie si cambiano dal pannello (ladder_band_2 … ladder_band_6).
--    La sfida di promozione, i punti e le retrocessioni a serie spariscono: sali e scendi solo con l'Elo.
--    Le sfide tra duellanti muovono l'Elo di entrambi, come prima.
-- 2. RUN: ogni duellante registra i tornei che gioca nei negozi e le sue partite BO3.
--    Per ogni partita annota il proprio deck, l'avversario (iscritto o no) e il suo deck, il lancio del dado, il risultato e le note.
--    Ogni partita RUN muove SOLO l'Elo di chi la registra, mai quello dell'avversario.
--    Fattore K: run_k. Avversario non iscritto: vale run_unknown_elo.
--    Un torneo si registra solo con la data di oggi, mai con date passate. Le partite si aggiungono fino alle 6:00 del giorno dopo.
--    I risultati contano subito. Chiunque può segnalare un torneo o una partita sospetta.
--    Lo staff (moderatori e amministratori) può annullarli: l'Elo viene ricalcolato come se non ci fossero mai stati.
--    Le note delle partite le vede solo chi le ha scritte (e lo staff).
-- 3. Statistiche separate in classifica: Sfide (V/P/S) e RUN (V/P/S, tornei).
--    Al cambio di rango arriva una notifica.
--
-- Garanzie: non cancella partite, saldi o storico.
-- I vecchi ranghi a punti restano nelle tabelle, ma non si usano più.
-- Annullamento: black-market-run-down.sql.
-- Test (solo su un database di prova vuoto): black-market-run-test.sql.
-- =====================================================================
begin;

do $$ begin
  if to_regclass('public.ladder_seasons') is null or to_regclass('public.ladder_ranks') is null then
    raise exception 'Prima esegui le migrazioni fino alla 067 (black-market-ladder-stagioni-nomi.sql). Non è stato modificato nulla.';
  end if;
end $$;

-- ---------- impostazioni ----------
insert into public.system_settings (key, value_int, description) values
 ('ladder_band_2', 1100, 'Ranghi: Elo minimo per Paladino'),
 ('ladder_band_3', 1200, 'Ranghi: Elo minimo per Templare'),
 ('ladder_band_4', 1300, 'Ranghi: Elo minimo per Sovrano'),
 ('ladder_band_5', 1450, 'Ranghi: Elo minimo per Titano'),
 ('ladder_band_6', 1600, 'Ranghi: Elo minimo per Vertex'),
 ('run_k', 20, 'RUN: fattore K delle partite di torneo (muovono solo l''Elo di chi le registra)'),
 ('run_unknown_elo', 1000, 'RUN: Elo che si assegna a un avversario non iscritto'),
 ('run_max_day', 2, 'RUN: tornei registrabili al giorno da ogni duellante'),
 ('run_max_matches', 12, 'RUN: partite massime per torneo')
on conflict (key) do nothing;
-- le regole dei ranghi a punti non servono più
delete from public.system_settings where key in ('ladder_rank_wins','ladder_rank_demote','ladder_rank_gap');

-- ---------- Elo: picco stagionale e statistiche RUN ----------
alter table public.ladder_ratings add column if not exists peak_elo integer;
alter table public.ladder_ratings add column if not exists run_wins integer not null default 0;
alter table public.ladder_ratings add column if not exists run_draws integer not null default 0;
alter table public.ladder_ratings add column if not exists run_losses integer not null default 0;
update public.ladder_ratings set peak_elo = elo where peak_elo is null or peak_elo < elo;

create or replace function public.ladder_tier(p_elo integer) returns smallint language sql stable set search_path = public as $$
  select (case when p_elo >= coalesce(public._setting('ladder_band_6'), 1600) then 6
               when p_elo >= coalesce(public._setting('ladder_band_5'), 1450) then 5
               when p_elo >= coalesce(public._setting('ladder_band_4'), 1300) then 4
               when p_elo >= coalesce(public._setting('ladder_band_3'), 1200) then 3
               when p_elo >= coalesce(public._setting('ladder_band_2'), 1100) then 2
               else 1 end)::smallint $$;
create or replace function public.ladder_band_min(p_tier integer) returns integer language sql stable set search_path = public as $$
  select case when p_tier <= 1 then 0 when p_tier > 6 then null else coalesce(public._setting('ladder_band_' || p_tier), (array[0,1100,1200,1300,1450,1600])[p_tier]) end $$;

-- picco: si aggiorna da solo a ogni variazione dell'Elo
create or replace function public._trg_ladder_peak() returns trigger language plpgsql set search_path = public as $$
begin
  if new.peak_elo is null or new.elo > new.peak_elo then new.peak_elo := new.elo; end if;
  return new;
end $$;
drop trigger if exists ladder_peak on public.ladder_ratings;
create trigger ladder_peak before insert or update on public.ladder_ratings for each row execute function public._trg_ladder_peak();

-- cambio di fascia: aggiorna il rango salvato e avvisa il duellante (in silenzio durante ricalcoli e azzeramenti)
create or replace function public._trg_ladder_band() returns trigger language plpgsql security definer set search_path = public as $$
declare t0 smallint := case when tg_op = 'UPDATE' then public.ladder_tier(old.elo) else 1 end; t1 smallint := public.ladder_tier(new.elo);
begin
  insert into public.ladder_ranks (user_id, format, tier) values (new.user_id, new.format, t1)
    on conflict (user_id, format) do update set tier = excluded.tier, updated_at = now() where public.ladder_ranks.tier <> excluded.tier;
  if t1 <> t0 and coalesce(current_setting('app.ladder_correct', true), '') <> 'on' and coalesce(current_setting('app.vx_quiet', true), '') <> 'on' then
    begin
      if t1 > t0 then
        perform public._notify(new.user_id, 'ladder_rank', '🏆 Sei ' || public.ladder_rank_name(t1) || '!',
          format('Hai raggiunto %s Elo in %s: sei salito a %s.', new.elo, new.format, public.ladder_rank_name(t1)), 'index.html#/classifica', 'ladder_rating', gen_random_uuid());
      else
        perform public._notify(new.user_id, 'ladder_rank', 'Sei sceso a ' || public.ladder_rank_name(t1),
          format('Il tuo Elo in %s è %s. Ti mancano %s punti per tornare %s.', new.format, new.elo, public.ladder_band_min(t0) - new.elo, public.ladder_rank_name(t0)), 'index.html#/classifica', 'ladder_rating', gen_random_uuid());
      end if;
    exception when others then raise warning 'notifica rango non inviata: %', sqlerrm; end;
  end if;
  return null;
end $$;
drop trigger if exists ladder_band on public.ladder_ratings;
create trigger ladder_band after insert or update of elo on public.ladder_ratings for each row execute function public._trg_ladder_band();
update public.ladder_ranks k set tier = public.ladder_tier(r.elo), points = 0, loss_streak = 0, updated_at = now()
  from public.ladder_ratings r where r.user_id = k.user_id and r.format = k.format;
update public.ladder_ranks k set tier = 1, points = 0, loss_streak = 0
  where not exists (select 1 from public.ladder_ratings r where r.user_id = k.user_id and r.format = k.format) and (tier <> 1 or points <> 0);

-- ---------- niente più sfide di promozione ----------
drop trigger if exists ladder_rank_on_close on public.ladder_matches;
update public.ladder_matches set promo = false where promo and status in ('pending','accepted','reported','disputed');

create or replace function public._trg_ladder_rank_insert() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.kind not in ('ladder','both') then return new; end if;
  if not exists (select 1 from public.ladder_ranks where user_id = new.challenger_id and format = new.format) then raise exception 'Iscriviti prima alla Ladder %', new.format; end if;
  if not exists (select 1 from public.ladder_ranks where user_id = new.opponent_id and format = new.format) then raise exception 'Questo duellante non è iscritto alla Ladder %', new.format; end if;
  new.promo := false;
  new.matched := coalesce(current_setting('tempio.ladder_matched', true), '') = '1';
  return new;
end $$;

create or replace function public.ladder_promo_challenge(p_opponent uuid, p_format text, p_message text, p_request_id text) returns uuid
language plpgsql security definer set search_path = public as $$
begin
  raise exception 'La sfida di promozione non esiste più: i ranghi dipendono dal tuo Elo';
end $$;

create or replace function public.ladder_find(p_format text, p_promo boolean, p_request_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v uuid := auth.uid(); me_elo integer; opp uuid; v_id uuid; start_elo integer := coalesce(public._setting('ladder_start_elo'), 1000);
begin
  perform public._require_module('ladder');
  if v is null then raise exception 'Accesso richiesto'; end if;
  if p_format is null or p_format not in ('Advanced','Edison') then raise exception 'Formato non valido'; end if;
  select m.id, m.opponent_id into v_id, opp from public.ladder_matches m where m.challenger_id = v and m.client_request_id = p_request_id;
  if found then return jsonb_build_object('id', v_id, 'opponent', opp); end if;
  if not exists (select 1 from public.ladder_ranks where user_id = v and format = p_format) then raise exception 'Iscriviti prima alla Ladder %', p_format; end if;
  select coalesce((select elo from public.ladder_ratings where user_id = v and format = p_format), start_elo) into me_elo;
  select k.user_id into opp
  from public.ladder_ranks k join public.profiles p on p.id = k.user_id
  left join public.ladder_ratings r on r.user_id = k.user_id and r.format = k.format
  where k.format = p_format and k.user_id <> v and not p.suspended
    and not exists (select 1 from public.ladder_matches m where m.status in ('pending','accepted','reported','disputed')
                      and least(m.challenger_id, m.opponent_id) = least(v, k.user_id) and greatest(m.challenger_id, m.opponent_id) = greatest(v, k.user_id))
    and not exists (select 1 from public.ladder_matches m where m.status in ('declined','expired','cancelled') and coalesce(m.responded_at, m.created_at) > clock_timestamp() - interval '24 hours'
                      and least(m.challenger_id, m.opponent_id) = least(v, k.user_id) and greatest(m.challenger_id, m.opponent_id) = greatest(v, k.user_id))
    and (select count(*) from public.ladder_matches m where k.user_id in (m.challenger_id, m.opponent_id) and m.status in ('pending','accepted')) < 4
  order by abs(coalesce(r.elo, start_elo) - me_elo)
           + least(60, extract(epoch from clock_timestamp() - coalesce(r.last_match_at, k.joined_at)) / 86400) * 6 + random() * 40
           + 150 * (select count(*) from public.ladder_matches m where m.status = 'closed' and m.closed_at > clock_timestamp() - interval '24 hours'
                      and least(m.challenger_id, m.opponent_id) = least(v, k.user_id) and greatest(m.challenger_id, m.opponent_id) = greatest(v, k.user_id))
  limit 1;
  if opp is null then raise exception 'Nessun avversario disponibile ora: riprova più tardi o invita un amico'; end if;
  perform set_config('tempio.ladder_matched', '1', true);
  v_id := public.ladder_challenge(opp, p_format, 'Abbinamento automatico del Tempio', p_request_id, 'ladder');
  perform set_config('tempio.ladder_matched', '', true);
  return jsonb_build_object('id', v_id, 'opponent', opp);
end $$;

-- ---------- RUN: tabelle ----------
create table if not exists public.run_tournaments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete restrict,
  format text not null check (format in ('Advanced','Edison')),
  store text not null check (char_length(store) between 2 and 60),
  name text check (name is null or char_length(name) between 2 and 60),
  deck text not null check (char_length(deck) between 2 and 60),
  played_on date not null,
  players smallint check (players is null or players between 2 and 512),
  placement smallint check (placement is null or placement between 1 and 512),
  status text not null default 'active' check (status in ('active','annulled')),
  annulled_by uuid references public.profiles(id),
  annulled_reason text,
  annulled_at timestamptz,
  client_request_id text not null,
  created_at timestamptz not null default clock_timestamp(),
  unique (user_id, client_request_id),
  check (placement is null or players is null or placement <= players)
);
create index if not exists run_tournaments_user on public.run_tournaments (user_id, created_at desc);
create index if not exists run_tournaments_recent on public.run_tournaments (created_at desc);

create table if not exists public.run_matches (
  id uuid primary key default gen_random_uuid(),
  tournament_id uuid not null references public.run_tournaments(id) on delete restrict,
  user_id uuid not null references public.profiles(id) on delete restrict,
  format text not null check (format in ('Advanced','Edison')),
  round smallint not null check (round between 1 and 64),
  my_deck text not null check (char_length(my_deck) between 2 and 60),
  opp_user uuid references public.profiles(id) on delete restrict,
  opp_name text not null check (char_length(opp_name) between 2 and 40),
  opp_deck text not null check (char_length(opp_deck) between 2 and 60),
  die_won boolean,
  score text not null check (score in ('2-0','2-1','1-0','1-1','0-0','0-1','1-2','0-2')),
  result text not null check (result in ('win','draw','loss')),
  notes text check (notes is null or char_length(notes) <= 500),
  status text not null default 'active' check (status in ('active','removed','annulled')),
  opp_elo integer, elo_before integer, elo_delta integer,
  client_request_id text not null,
  created_at timestamptz not null default clock_timestamp(),
  unique (user_id, client_request_id),
  check (opp_user is null or opp_user <> user_id)
);
create index if not exists run_matches_tour on public.run_matches (tournament_id, round);
create index if not exists run_matches_user on public.run_matches (user_id, created_at desc);
create index if not exists run_matches_opp on public.run_matches (opp_user) where opp_user is not null;

create table if not exists public.run_reports (
  id uuid primary key default gen_random_uuid(),
  tournament_id uuid not null references public.run_tournaments(id) on delete restrict,
  match_id uuid references public.run_matches(id) on delete restrict,
  reporter_id uuid not null references public.profiles(id) on delete restrict,
  reason text not null check (char_length(reason) between 5 and 300),
  status text not null default 'open' check (status in ('open','upheld','dismissed')),
  handled_by uuid references public.profiles(id),
  handled_reason text,
  handled_at timestamptz,
  created_at timestamptz not null default clock_timestamp()
);
create unique index if not exists run_reports_once on public.run_reports (reporter_id, tournament_id, coalesce(match_id, '00000000-0000-0000-0000-000000000000'::uuid));

-- ---------- RUN: lettura ----------
create or replace function public._is_staff() returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role in ('admin','moderator') and not suspended) $$;

alter table public.run_tournaments enable row level security;
alter table public.run_matches enable row level security;
alter table public.run_reports enable row level security;
drop policy if exists run_tournaments_read on public.run_tournaments;
create policy run_tournaments_read on public.run_tournaments for select to authenticated using (public._module_on('ladder') or public.is_admin());
drop policy if exists run_matches_read on public.run_matches;   -- tabella completa (con le note): solo chi l'ha scritta e lo staff
create policy run_matches_read on public.run_matches for select to authenticated using (user_id = auth.uid() or public._is_staff());
drop policy if exists run_reports_read on public.run_reports;
create policy run_reports_read on public.run_reports for select to authenticated using (reporter_id = auth.uid() or public._is_staff());
revoke all on public.run_tournaments, public.run_matches, public.run_reports from public, anon, authenticated;
grant select on public.run_tournaments, public.run_matches, public.run_reports to authenticated;

-- partite di tutti, senza note: per vedere i tornei degli altri e segnalarli
create or replace view public.run_matches_v as
  select m.id, m.tournament_id, m.user_id, m.format, m.round, m.my_deck, m.opp_user, m.opp_name, m.opp_deck, m.die_won, m.score, m.result,
         m.status, m.opp_elo, m.elo_before, m.elo_delta, m.created_at
  from public.run_matches m
  where m.status <> 'removed' and (public._module_on('ladder') or public.is_admin());
revoke all on public.run_matches_v from public, anon, authenticated;
grant select on public.run_matches_v to authenticated;

-- ---------- classifica: Elo visibile, rango = fascia ----------
drop view if exists public.ladder_rank_standings_v;
create view public.ladder_rank_standings_v as
  with ss as (select to_timestamp(coalesce(public._setting('ladder_season_start'), 0)) as t),
  rt as (select t.user_id, t.format, count(*)::integer as n from public.run_tournaments t, ss where t.status = 'active' and t.created_at >= ss.t group by 1, 2)
  select k.user_id, p.nickname, p.avatar, k.format,
         coalesce(r.elo, coalesce(public._setting('ladder_start_elo'), 1000)) as elo,
         coalesce(r.peak_elo, r.elo, coalesce(public._setting('ladder_start_elo'), 1000)) as peak_elo,
         public.ladder_tier(coalesce(r.elo, coalesce(public._setting('ladder_start_elo'), 1000))) as tier,
         public.ladder_rank_name(public.ladder_tier(coalesce(r.elo, coalesce(public._setting('ladder_start_elo'), 1000)))) as rank_name,
         public.ladder_band_min(public.ladder_tier(coalesce(r.elo, coalesce(public._setting('ladder_start_elo'), 1000)))) as tier_min,
         public.ladder_band_min(public.ladder_tier(coalesce(r.elo, coalesce(public._setting('ladder_start_elo'), 1000))) + 1) as next_elo,
         coalesce(r.wins, 0) as wins, coalesce(r.draws, 0) as draws, coalesce(r.losses, 0) as losses,
         coalesce(r.run_wins, 0) as run_wins, coalesce(r.run_draws, 0) as run_draws, coalesce(r.run_losses, 0) as run_losses,
         coalesce(rt.n, 0) as run_tournaments,
         (coalesce(r.wins, 0) + coalesce(r.draws, 0) + coalesce(r.losses, 0))::integer as matches,
         (coalesce(r.run_wins, 0) + coalesce(r.run_draws, 0) + coalesce(r.run_losses, 0))::integer as run_matches,
         r.last_match_at, k.joined_at,
         rank() over (partition by k.format order by coalesce(r.elo, coalesce(public._setting('ladder_start_elo'), 1000)) desc,
                      (coalesce(r.wins, 0) + coalesce(r.run_wins, 0)) desc, p.nickname)::integer as position
  from public.ladder_ranks k join public.profiles p on p.id = k.user_id
  left join public.ladder_ratings r on r.user_id = k.user_id and r.format = k.format
  left join rt on rt.user_id = k.user_id and rt.format = k.format
  where not p.suspended and public._module_on('ladder');
revoke all on public.ladder_rank_standings_v from public, anon, authenticated;
grant select on public.ladder_rank_standings_v to authenticated;

-- ---------- ricalcolo: sfide, eventi svizzeri e partite RUN, in ordine di tempo ----------
create or replace function public._ladder_rebuild(p_format text) returns void language plpgsql security definer set search_path = public as $$
declare m record; ea integer; eo integer; da integer; s numeric;
        st integer := coalesce(public._setting('ladder_start_elo'), 1000); k integer := coalesce(public._setting('ladder_k'), 32);
        kr integer := coalesce(public._setting('run_k'), 20); ue integer := coalesce(public._setting('run_unknown_elo'), coalesce(public._setting('ladder_start_elo'), 1000));
        prev text := coalesce(current_setting('app.ladder_correct', true), '');
        sw boolean := (p_format = public._swiss_elo_format());
        ss timestamptz := to_timestamp(coalesce(public._setting('ladder_season_start'), 0));   -- inizio stagione: le partite prima non contano
begin
  if p_format not in ('Advanced','Edison') then return; end if;
  perform set_config('app.ladder_correct', 'on', true);          -- aggiorna le variazioni mostrate nei match chiusi (il guardiano lo consente solo qui)
  perform 1 from public.ladder_ratings where format = p_format order by user_id for update;
  update public.ladder_ratings set elo = st, peak_elo = st, wins = 0, draws = 0, losses = 0, run_wins = 0, run_draws = 0, run_losses = 0, last_match_at = null where format = p_format;
  delete from public.event_match_elo where format = p_format;
  for m in
    select 'ladder'::text as src, lm.id, null::uuid as ev, lm.challenger_id as pa, lm.opponent_id as pb, lm.reported_result as res, lm.closed_at as t
      from public.ladder_matches lm
     where lm.status = 'closed' and lm.format = p_format and lm.kind in ('ladder','both') and lm.closed_at >= ss
    union all
    select 'event'::text, mt.id, mt.event_id, mt.player_a, mt.player_b, case when mt.winner_id = mt.player_a then 'challenger' else 'opponent' end, mt.verified_at
      from public.matches mt join public.events ev on ev.id = mt.event_id
     where sw and ev.event_format = 'swiss' and ev.event_status <> 'cancelled' and mt.status = 'verified' and mt.winner_id is not null and mt.verified_at >= ss
    union all
    select 'run'::text, rm.id, null::uuid, rm.user_id, rm.opp_user, case rm.result when 'win' then 'challenger' when 'loss' then 'opponent' else 'draw' end, rm.created_at
      from public.run_matches rm join public.run_tournaments rt on rt.id = rm.tournament_id
     where rm.status = 'active' and rt.status = 'active' and rm.format = p_format and rm.created_at >= ss
    order by t, id
  loop
    s := case m.res when 'challenger' then 1.0 when 'opponent' then 0.0 else 0.5 end;
    if m.src = 'run' then
      insert into public.ladder_ratings (user_id, format, elo) values (m.pa, p_format, st) on conflict do nothing;
      select elo into ea from public.ladder_ratings where user_id = m.pa and format = p_format;
      eo := coalesce((select elo from public.ladder_ratings where user_id = m.pb and format = p_format), case when m.pb is null then ue else st end);
      da := round(kr * (s - 1.0 / (1.0 + power(10.0, (eo - ea) / 400.0))))::integer;
      update public.ladder_ratings set elo = greatest(0, elo + da), last_match_at = m.t,
        run_wins = run_wins + (m.res = 'challenger')::integer, run_draws = run_draws + (m.res = 'draw')::integer, run_losses = run_losses + (m.res = 'opponent')::integer
        where user_id = m.pa and format = p_format;
      update public.run_matches set elo_before = ea, opp_elo = eo, elo_delta = da where id = m.id;
      continue;
    end if;
    insert into public.ladder_ratings (user_id, format, elo) values (m.pa, p_format, st), (m.pb, p_format, st) on conflict do nothing;
    select elo into ea from public.ladder_ratings where user_id = m.pa and format = p_format;
    select elo into eo from public.ladder_ratings where user_id = m.pb and format = p_format;
    da := round(k * (s - 1.0 / (1.0 + power(10.0, (eo - ea) / 400.0))))::integer;
    update public.ladder_ratings set elo = greatest(0, elo + da), last_match_at = m.t,
      wins = wins + (m.res = 'challenger')::integer, draws = draws + (m.res = 'draw')::integer, losses = losses + (m.res = 'opponent')::integer
      where user_id = m.pa and format = p_format;
    update public.ladder_ratings set elo = greatest(0, elo - da), last_match_at = m.t,
      wins = wins + (m.res = 'opponent')::integer, draws = draws + (m.res = 'draw')::integer, losses = losses + (m.res = 'challenger')::integer
      where user_id = m.pb and format = p_format;
    if m.src = 'ladder' then
      update public.ladder_matches set elo_challenger_before = ea, elo_opponent_before = eo, elo_challenger_delta = da, elo_opponent_delta = -da where id = m.id;
    else
      insert into public.event_match_elo (match_id, event_id, format, a_before, b_before, a_delta, b_delta, at) values (m.id, m.ev, p_format, ea, eo, da, -da, m.t);
    end if;
  end loop;
  perform set_config('app.ladder_correct', prev, true);
end $$;

-- ---------- nuova stagione: azzera anche le statistiche RUN e il picco ----------
create or replace function public._ladder_new_season() returns jsonb language plpgsql security definer set search_path = public as $$
declare st integer := coalesce(public._setting('ladder_start_elo'), 1000); t integer := floor(extract(epoch from now()))::integer;
        nr integer; nk integer; np integer; prev text := coalesce(current_setting('app.vx_quiet', true), '');
begin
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
  return jsonb_build_object('season_start', to_timestamp(t), 'ratings', nr, 'ranks', nk, 'promo_cleared', np);
end $$;

-- ---------- RUN: notifiche ----------
do $$ declare d text; ks text[]; begin
  select pg_get_constraintdef(oid) into d from pg_constraint where conname = 'notifications_kind_check' and conrelid = 'public.notifications'::regclass;
  select array_agg(distinct m[1]) into ks from regexp_matches(coalesce(d, ''), '([a-z][a-z_]+)', 'g') m where m[1] not in ('check','kind','any','array','text');
  ks := array(select distinct k from unnest(coalesce(ks, '{}') || array['ladder_run_vs','ladder_run_report','ladder_run_annul'] || coalesce((select array_agg(distinct kind) from public.notifications), '{}')) k order by 1);
  alter table public.notifications drop constraint if exists notifications_kind_check;
  execute format('alter table public.notifications add constraint notifications_kind_check check (kind = any (%L::text[]))', ks);
end $$;

-- ---------- RUN: funzioni del duellante ----------
create or replace function public._run_today() returns date language sql stable as $$ select (clock_timestamp() at time zone 'Europe/Rome')::date $$;
-- le partite di un torneo si aggiungono fino alle 6:00 (ora italiana) del giorno dopo
create or replace function public._run_open(p_played_on date) returns boolean language sql stable as $$
  select (clock_timestamp() at time zone 'Europe/Rome') < (p_played_on + 1)::timestamp + interval '6 hours' $$;

create or replace function public.run_tournament_create(p_format text, p_store text, p_name text, p_deck text, p_players integer, p_request_id text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v uuid; t public.run_tournaments%rowtype; n integer;
begin
  perform public._require_module('ladder');
  v := public._need_role(array['user','organizer','admin']::public.app_role[]);
  if p_request_id is null or char_length(p_request_id) < 8 or char_length(p_request_id) > 64 then raise exception 'Richiesta non valida'; end if;
  select * into t from public.run_tournaments where user_id = v and client_request_id = p_request_id;
  if found then return to_jsonb(t); end if;
  if p_format is null or p_format not in ('Advanced','Edison') then raise exception 'Formato non valido: Advanced o Edison'; end if;
  if char_length(btrim(coalesce(p_store, ''))) < 2 then raise exception 'Scrivi il nome del negozio'; end if;
  if char_length(btrim(coalesce(p_deck, ''))) < 2 then raise exception 'Scrivi il deck che hai giocato'; end if;
  if p_players is not null and (p_players < 2 or p_players > 512) then raise exception 'Numero di partecipanti non valido'; end if;
  perform 1 from public.profiles where id = v for update;
  select count(*) into n from public.run_tournaments where user_id = v and played_on = public._run_today();
  if n >= coalesce(public._setting('run_max_day'), 2) then raise exception 'Hai già registrato % tornei oggi', n; end if;
  insert into public.ladder_ranks (user_id, format) values (v, p_format) on conflict do nothing;   -- chi gioca RUN entra in classifica
  insert into public.run_tournaments (user_id, format, store, name, deck, played_on, players, client_request_id)
    values (v, p_format, left(btrim(p_store), 60), nullif(left(btrim(coalesce(p_name, '')), 60), ''), left(btrim(p_deck), 60), public._run_today(), p_players, p_request_id)
    returning * into t;
  perform public._audit(v, 'run_tournament_create', 'run_tournament', t.id::text, null, to_jsonb(t), null);
  return to_jsonb(t);
end $$;

create or replace function public.run_tournament_update(p_id uuid, p_players integer, p_placement integer)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v uuid; t public.run_tournaments%rowtype;
begin
  perform public._require_module('ladder');
  v := public._need_role(array['user','organizer','admin']::public.app_role[]);
  select * into t from public.run_tournaments where id = p_id for update;
  if not found or t.user_id <> v then raise exception 'Torneo non trovato'; end if;
  if t.status <> 'active' then raise exception 'Questo torneo è stato annullato dallo staff'; end if;
  if not public._run_open(t.played_on) then raise exception 'Il torneo è chiuso: si modifica solo fino alle 6:00 del giorno dopo'; end if;
  if p_players is not null and (p_players < 2 or p_players > 512) then raise exception 'Numero di partecipanti non valido'; end if;
  if p_placement is not null and (p_placement < 1 or p_placement > coalesce(p_players, 512)) then raise exception 'Piazzamento non valido'; end if;
  update public.run_tournaments set players = p_players, placement = p_placement where id = p_id returning * into t;
  return to_jsonb(t);
end $$;

create or replace function public.run_match_add(p_tournament uuid, p_my_deck text, p_opp_user uuid, p_opp_name text, p_opp_deck text,
  p_die_won boolean, p_score text, p_notes text, p_request_id text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v uuid; t public.run_tournaments%rowtype; m public.run_matches%rowtype; n integer; a integer; b integer; res text; s numeric;
        ea integer; eo integer; da integer; st integer := coalesce(public._setting('ladder_start_elo'), 1000);
        kr integer := coalesce(public._setting('run_k'), 20); ue integer := coalesce(public._setting('run_unknown_elo'), st); onick text; dk text;
begin
  perform public._require_module('ladder');
  v := public._need_role(array['user','organizer','admin']::public.app_role[]);
  if p_request_id is null or char_length(p_request_id) < 8 or char_length(p_request_id) > 64 then raise exception 'Richiesta non valida'; end if;
  select * into m from public.run_matches where user_id = v and client_request_id = p_request_id;
  if found then return to_jsonb(m) - 'notes'; end if;
  select * into t from public.run_tournaments where id = p_tournament for update;
  if not found or t.user_id <> v then raise exception 'Torneo non trovato'; end if;
  if t.status <> 'active' then raise exception 'Questo torneo è stato annullato dallo staff'; end if;
  if not public._run_open(t.played_on) then raise exception 'Il torneo è chiuso: le partite si aggiungono fino alle 6:00 del giorno dopo'; end if;
  select count(*) into n from public.run_matches where tournament_id = t.id and status = 'active';
  if n >= coalesce(public._setting('run_max_matches'), 12) then raise exception 'Hai già registrato % partite in questo torneo', n; end if;
  if p_score is null or p_score not in ('2-0','2-1','1-0','1-1','0-0','0-1','1-2','0-2') then raise exception 'Risultato non valido'; end if;
  if char_length(btrim(coalesce(p_opp_deck, ''))) < 2 then raise exception 'Scrivi il deck dell''avversario'; end if;
  if p_notes is not null and char_length(p_notes) > 500 then raise exception 'Note troppo lunghe (massimo 500 caratteri)'; end if;
  if p_opp_user is not null then
    if p_opp_user = v then raise exception 'Non puoi registrare una partita contro te stesso'; end if;
    select nickname into onick from public.profiles where id = p_opp_user;
    if onick is null then raise exception 'Avversario non trovato'; end if;
  else
    onick := left(btrim(coalesce(p_opp_name, '')), 40);
    if char_length(onick) < 2 then raise exception 'Scrivi il nome dell''avversario'; end if;
  end if;
  dk := left(coalesce(nullif(btrim(coalesce(p_my_deck, '')), ''), t.deck), 60);
  if char_length(dk) < 2 then raise exception 'Scrivi il deck che hai giocato'; end if;
  a := split_part(p_score, '-', 1)::integer; b := split_part(p_score, '-', 2)::integer;
  res := case when a > b then 'win' when a < b then 'loss' else 'draw' end;
  s := case res when 'win' then 1.0 when 'loss' then 0.0 else 0.5 end;
  insert into public.ladder_ranks (user_id, format) values (v, t.format) on conflict do nothing;
  insert into public.ladder_ratings (user_id, format, elo) values (v, t.format, st) on conflict do nothing;
  select elo into ea from public.ladder_ratings where user_id = v and format = t.format for update;
  eo := coalesce((select elo from public.ladder_ratings where user_id = p_opp_user and format = t.format), case when p_opp_user is null then ue else st end);
  da := round(kr * (s - 1.0 / (1.0 + power(10.0, (eo - ea) / 400.0))))::integer;
  insert into public.run_matches (tournament_id, user_id, format, round, my_deck, opp_user, opp_name, opp_deck, die_won, score, result, notes,
                                  opp_elo, elo_before, elo_delta, client_request_id)
    values (t.id, v, t.format, coalesce((select max(round) from public.run_matches where tournament_id = t.id), 0) + 1,
            dk, p_opp_user, onick, left(btrim(p_opp_deck), 60), p_die_won, p_score, res,
            nullif(btrim(coalesce(p_notes, '')), ''), eo, ea, da, p_request_id)
    returning * into m;
  update public.ladder_ratings set elo = greatest(0, elo + da), last_match_at = clock_timestamp(),
    run_wins = run_wins + (res = 'win')::integer, run_draws = run_draws + (res = 'draw')::integer, run_losses = run_losses + (res = 'loss')::integer
    where user_id = v and format = t.format;
  if p_opp_user is not null then
    begin
      perform public._notify(p_opp_user, 'ladder_run_vs', 'RUN: ' || (select nickname from public.profiles where id = v) || ' ha registrato una partita contro di te',
        format('%s al torneo di %s (%s). Il tuo Elo non cambia. Se non è vero, segnalala dalla sezione RUN.',
               case res when 'win' then 'Dice di averti battuto ' || p_score when 'loss' then 'Dice di aver perso ' || p_score else 'Pareggio ' || p_score end, t.store, t.format),
        'index.html#/run/t/' || t.id, 'run_match', m.id);
    exception when others then raise warning 'notifica RUN non inviata: %', sqlerrm; end;
  end if;
  return to_jsonb(m) - 'notes' || jsonb_build_object('elo_after', greatest(0, ea + da));
end $$;

-- togliere una partita sbagliata (solo la propria, finché il torneo è aperto): l'Elo si ricalcola
create or replace function public.run_match_remove(p_id uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare v uuid; m public.run_matches%rowtype; t public.run_tournaments%rowtype; e integer;
begin
  perform public._require_module('ladder');
  v := public._need_role(array['user','organizer','admin']::public.app_role[]);
  select * into m from public.run_matches where id = p_id for update;
  if not found or m.user_id <> v then raise exception 'Partita non trovata'; end if;
  if m.status <> 'active' then raise exception 'Partita già tolta o annullata'; end if;
  select * into t from public.run_tournaments where id = m.tournament_id;
  if not public._run_open(t.played_on) then raise exception 'Il torneo è chiuso: per correggere chiedi allo staff'; end if;
  update public.run_matches set status = 'removed' where id = p_id;
  perform public._ladder_rebuild(m.format);
  select elo into e from public.ladder_ratings where user_id = v and format = m.format;
  perform public._audit(v, 'run_match_remove', 'run_match', p_id::text, to_jsonb(m) - 'notes', null, null);
  return jsonb_build_object('removed', p_id, 'elo', e);
end $$;

create or replace function public.run_report(p_tournament uuid, p_match uuid, p_reason text) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid; t public.run_tournaments%rowtype; m public.run_matches%rowtype; r uuid; s record; who text;
begin
  perform public._require_module('ladder');
  v := public._need_role(array['user','organizer','admin']::public.app_role[]);
  if p_reason is null or char_length(btrim(p_reason)) < 5 then raise exception 'Spiega in poche parole cosa non torna'; end if;
  if p_match is not null then
    select * into m from public.run_matches where id = p_match;
    if not found or m.status = 'removed' then raise exception 'Partita non trovata'; end if;
    p_tournament := m.tournament_id;
  end if;
  select * into t from public.run_tournaments where id = p_tournament;
  if not found then raise exception 'Torneo non trovato'; end if;
  if t.user_id = v then raise exception 'Non puoi segnalare un tuo torneo'; end if;
  if t.status <> 'active' or (p_match is not null and m.status <> 'active') then raise exception 'Già annullato dallo staff'; end if;
  begin
    insert into public.run_reports (tournament_id, match_id, reporter_id, reason) values (t.id, p_match, v, left(btrim(p_reason), 300)) returning id into r;
  exception when unique_violation then raise exception 'Hai già segnalato questo %', case when p_match is null then 'torneo' else 'risultato' end; end;
  select nickname into who from public.profiles where id = t.user_id;
  for s in select id from public.profiles where role in ('admin','moderator') and not suspended loop
    begin
      perform public._notify(s.id, 'ladder_run_report', 'Segnalazione RUN', format('Un duellante segnala %s di %s (%s): «%s»', case when p_match is null then 'il torneo' else 'una partita' end, who, t.store, left(btrim(p_reason), 120)),
        'admin.html#run', 'run_report', r);
    exception when others then null; end;
  end loop;
  perform public._audit(v, 'run_report', 'run_tournament', t.id::text, null, jsonb_build_object('report', r, 'match', p_match, 'reason', btrim(p_reason)), null);
  return r;
end $$;

-- ---------- RUN: staff ----------
create or replace function public.admin_run_annul(p_tournament uuid, p_match uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v uuid; t public.run_tournaments%rowtype; m public.run_matches%rowtype; n integer;
begin
  perform public._require_module('ladder');
  v := public._need_role(array['admin','moderator']::public.app_role[]);
  if p_reason is null or char_length(btrim(p_reason)) < 5 then raise exception 'Motivazione obbligatoria'; end if;
  if p_match is not null then
    select * into m from public.run_matches where id = p_match for update;
    if not found or m.status <> 'active' then raise exception 'Partita non trovata o già annullata'; end if;
    p_tournament := m.tournament_id;
  end if;
  select * into t from public.run_tournaments where id = p_tournament for update;
  if not found then raise exception 'Torneo non trovato'; end if;
  if p_match is null then
    if t.status <> 'active' then raise exception 'Torneo già annullato'; end if;
    update public.run_tournaments set status = 'annulled', annulled_by = v, annulled_reason = btrim(p_reason), annulled_at = clock_timestamp() where id = t.id;
    update public.run_matches set status = 'annulled' where tournament_id = t.id and status = 'active';
    get diagnostics n = row_count;
    update public.run_reports set status = 'upheld', handled_by = v, handled_reason = btrim(p_reason), handled_at = clock_timestamp() where tournament_id = t.id and status = 'open';
  else
    update public.run_matches set status = 'annulled' where id = p_match;
    n := 1;
    update public.run_reports set status = 'upheld', handled_by = v, handled_reason = btrim(p_reason), handled_at = clock_timestamp() where match_id = p_match and status = 'open';
  end if;
  perform public._ladder_rebuild(t.format);
  begin
    perform public._notify(t.user_id, 'ladder_run_annul', case when p_match is null then 'RUN: torneo annullato dallo staff' else 'RUN: partita annullata dallo staff' end,
      format('%s di %s (%s). Motivo: %s. Il tuo Elo è stato ricalcolato.', case when p_match is null then 'Il torneo' else 'Una partita del torneo' end, t.store, t.played_on, btrim(p_reason)),
      'index.html#/run', 'run_tournament', coalesce(p_match, t.id));
  exception when others then null; end;
  perform public._audit(v, 'admin_run_annul', case when p_match is null then 'run_tournament' else 'run_match' end, coalesce(p_match, t.id)::text,
    jsonb_build_object('tournament', t.id, 'user', t.user_id, 'matches', n), null, btrim(p_reason));
  return jsonb_build_object('tournament', t.id, 'match', p_match, 'annulled_matches', n);
end $$;

create or replace function public.admin_run_report_dismiss(p_id uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare v uuid; r public.run_reports%rowtype;
begin
  v := public._need_role(array['admin','moderator']::public.app_role[]);
  if p_reason is null or char_length(btrim(p_reason)) < 5 then raise exception 'Motivazione obbligatoria'; end if;
  select * into r from public.run_reports where id = p_id for update;
  if not found or r.status <> 'open' then raise exception 'Segnalazione non trovata o già gestita'; end if;
  update public.run_reports set status = 'dismissed', handled_by = v, handled_reason = btrim(p_reason), handled_at = clock_timestamp() where id = p_id;
  perform public._audit(v, 'admin_run_report_dismiss', 'run_report', p_id::text, to_jsonb(r), null, btrim(p_reason));
end $$;

revoke all on function public._trg_ladder_peak(), public._trg_ladder_band(), public._ladder_rebuild(text), public._ladder_new_season(),
  public._run_today(), public._run_open(date) from public, anon, authenticated;
revoke all on function public.run_tournament_create(text, text, text, text, integer, text), public.run_tournament_update(uuid, integer, integer),
  public.run_match_add(uuid, text, uuid, text, text, boolean, text, text, text), public.run_match_remove(uuid), public.run_report(uuid, uuid, text),
  public.admin_run_annul(uuid, uuid, text), public.admin_run_report_dismiss(uuid, text), public._is_staff() from public, anon;
grant execute on function public.run_tournament_create(text, text, text, text, integer, text), public.run_tournament_update(uuid, integer, integer),
  public.run_match_add(uuid, text, uuid, text, text, boolean, text, text, text), public.run_match_remove(uuid), public.run_report(uuid, uuid, text),
  public.admin_run_annul(uuid, uuid, text), public.admin_run_report_dismiss(uuid, text), public._is_staff(),
  public.ladder_tier(integer), public.ladder_band_min(integer) to authenticated;

commit;
