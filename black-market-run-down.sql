-- =====================================================================
-- ANNULLA LA MIGRAZIONE 068 (RUN ed Elo a fasce). Si può rieseguire.
-- ATTENZIONE: cancella i tornei RUN, le partite RUN e le segnalazioni.
-- Poi ricalcola l'Elo della stagione solo con le sfide.
-- Tornano i ranghi a punti con la sfida di promozione: tutti ripartono da Sentinella con 0 punti.
-- Se hai eseguito la 069 (black-market-vertex-premi.sql), annulla prima quella.
-- =====================================================================
begin;
do $$ begin
  if to_regclass('public.vx_badges') is not null then raise exception 'Annulla prima la migrazione 069 (black-market-vertex-premi-down.sql). Non è stato modificato nulla.'; end if;
end $$;
drop view if exists public.ladder_rank_standings_v;
drop function if exists public.run_tournament_create(text, text, text, text, integer, text);
drop function if exists public.run_tournament_update(uuid, integer, integer);
drop function if exists public.run_match_add(uuid, text, uuid, text, text, boolean, text, text, text);
drop function if exists public.run_match_remove(uuid);
drop function if exists public.run_report(uuid, uuid, text);
drop function if exists public.admin_run_annul(uuid, uuid, text);
drop function if exists public.admin_run_report_dismiss(uuid, text);
drop function if exists public._run_today();
drop function if exists public._run_open(date);
drop view if exists public.run_matches_v;
drop table if exists public.run_reports;
drop table if exists public.run_matches;
drop table if exists public.run_tournaments;
drop trigger if exists ladder_band on public.ladder_ratings;
drop trigger if exists ladder_peak on public.ladder_ratings;
drop function if exists public._trg_ladder_band();
drop function if exists public._trg_ladder_peak();
delete from public.system_settings where key in ('ladder_band_2','ladder_band_3','ladder_band_4','ladder_band_5','ladder_band_6','run_k','run_unknown_elo','run_max_day','run_max_matches');
insert into public.system_settings (key, value_int, description) values
 ('ladder_rank_wins', 3, 'Ladder a ranghi: vittorie nel rango per sbloccare la sfida di promozione'),
 ('ladder_rank_demote', 3, 'Ladder a ranghi: sconfitte di fila a 0 punti per scendere di rango'),
 ('ladder_rank_gap', 1, 'Ladder a ranghi: differenza massima di rango perché una partita conti per il rango')
on conflict (key) do nothing;

create view public.ladder_rank_standings_v as
 SELECT k.user_id,
    p.nickname,
    p.avatar,
    k.format,
    k.tier,
    ladder_rank_name((k.tier)::integer) AS rank_name,
    k.points,
    k.loss_streak,
    k.promotions,
    COALESCE(r.wins, 0) AS wins,
    COALESCE(r.draws, 0) AS draws,
    COALESCE(r.losses, 0) AS losses,
    ((COALESCE(r.wins, 0) + COALESCE(r.draws, 0)) + COALESCE(r.losses, 0)) AS matches,
    r.last_match_at,
    k.joined_at,
    (rank() OVER (PARTITION BY k.format ORDER BY k.tier DESC, k.points DESC, COALESCE(r.elo, 0) DESC, COALESCE(r.wins, 0) DESC, p.nickname))::integer AS "position"
   FROM ((ladder_ranks k
     JOIN profiles p ON ((p.id = k.user_id)))
     LEFT JOIN ladder_ratings r ON (((r.user_id = k.user_id) AND (r.format = k.format))))
  WHERE ((NOT p.suspended) AND _module_on('ladder'::text));
;
revoke all on public.ladder_rank_standings_v from public, anon, authenticated;
grant select on public.ladder_rank_standings_v to authenticated;

CREATE OR REPLACE FUNCTION public._ladder_rebuild(p_format text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare m record; ea integer; eo integer; da integer; s numeric;
        st integer := coalesce(public._setting('ladder_start_elo'), 1000); k integer := coalesce(public._setting('ladder_k'), 32);
        prev text := coalesce(current_setting('app.ladder_correct', true), '');
        sw boolean := (p_format = public._swiss_elo_format());
        ss timestamptz := to_timestamp(coalesce(public._setting('ladder_season_start'), 0));   -- inizio stagione: le partite prima non contano
begin
  if p_format not in ('Advanced','Edison') then return; end if;
  perform set_config('app.ladder_correct', 'on', true);          -- aggiorna le variazioni mostrate nei match chiusi (il guardiano lo consente solo qui)
  perform 1 from public.ladder_ratings where format = p_format order by user_id for update;
  update public.ladder_ratings set elo = st, wins = 0, draws = 0, losses = 0, last_match_at = null where format = p_format;
  delete from public.event_match_elo where format = p_format;
  for m in
    select 'ladder'::text as src, lm.id, null::uuid as ev, lm.challenger_id as pa, lm.opponent_id as pb, lm.reported_result as res, lm.closed_at as t
      from public.ladder_matches lm
     where lm.status = 'closed' and lm.format = p_format and lm.kind in ('ladder','both') and lm.closed_at >= ss
    union all
    select 'event'::text, mt.id, mt.event_id, mt.player_a, mt.player_b, case when mt.winner_id = mt.player_a then 'challenger' else 'opponent' end, mt.verified_at
      from public.matches mt join public.events ev on ev.id = mt.event_id
     where sw and ev.event_format = 'swiss' and ev.event_status <> 'cancelled' and mt.status = 'verified' and mt.winner_id is not null and mt.verified_at >= ss
    order by t, id
  loop
    insert into public.ladder_ratings (user_id, format, elo) values (m.pa, p_format, st), (m.pb, p_format, st) on conflict do nothing;
    select elo into ea from public.ladder_ratings where user_id = m.pa and format = p_format;
    select elo into eo from public.ladder_ratings where user_id = m.pb and format = p_format;
    s := case m.res when 'challenger' then 1.0 when 'opponent' then 0.0 else 0.5 end;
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
end $function$

;
CREATE OR REPLACE FUNCTION public._ladder_new_season()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare st integer := coalesce(public._setting('ladder_start_elo'), 1000); t integer := floor(extract(epoch from now()))::integer;
        nr integer; nk integer; np integer;
begin
  update public.system_settings set value_int = t, updated_at = now() where key = 'ladder_season_start';
  update public.ladder_ratings set elo = st, wins = 0, draws = 0, losses = 0, last_match_at = null;
  get diagnostics nr = row_count;
  update public.ladder_ranks set tier = 1, points = 0, loss_streak = 0, promotions = 0, updated_at = now();
  get diagnostics nk = row_count;
  update public.ladder_matches set promo = false where promo and status in ('pending','accepted','reported','disputed');
  get diagnostics np = row_count;
  update public.ladder_rank_log set reverted = true where not reverted;   -- stagione chiusa: annullare un vecchio match non tocca più i ranghi
  return jsonb_build_object('season_start', to_timestamp(t), 'ratings', nr, 'ranks', nk, 'promo_cleared', np);
end $function$

;
CREATE OR REPLACE FUNCTION public._trg_ladder_rank_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare tc smallint; to_ smallint; pc smallint; need integer := coalesce(public._setting('ladder_rank_wins'), 3);
begin
  if new.kind not in ('ladder','both') then return new; end if;
  select tier, points into tc, pc from public.ladder_ranks where user_id = new.challenger_id and format = new.format;
  if tc is null then raise exception 'Iscriviti prima alla Ladder %', new.format; end if;
  select tier into to_ from public.ladder_ranks where user_id = new.opponent_id and format = new.format;
  if to_ is null then raise exception 'Questo duellante non è iscritto alla Ladder %', new.format; end if;
  new.promo := coalesce(current_setting('tempio.ladder_promo', true), '') = '1';
  new.matched := coalesce(current_setting('tempio.ladder_matched', true), '') = '1';
  if new.promo then
    if tc >= 6 then raise exception 'Sei già al rango più alto'; end if;
    if pc < need then raise exception 'Per la sfida di promozione servono % vittorie nel rango', need; end if;
    if to_ <> tc then raise exception 'La sfida di promozione si gioca contro un duellante del tuo stesso rango (%)', public.ladder_rank_name(tc); end if;
    if exists (select 1 from public.ladder_matches where promo and challenger_id = new.challenger_id and format = new.format and status in ('pending','accepted','reported','disputed')) then
      raise exception 'Hai già una sfida di promozione in corso'; end if;
  end if;
  return new;
end $function$

;
CREATE OR REPLACE FUNCTION public.ladder_promo_challenge(p_opponent uuid, p_format text, p_message text, p_request_id text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id uuid; v_tier smallint;
begin
  select tier into v_tier from public.ladder_ranks where user_id = auth.uid() and format = p_format;
  perform set_config('tempio.ladder_promo', '1', true);
  v_id := public.ladder_challenge(p_opponent, p_format, coalesce(nullif(btrim(p_message), ''), 'Sfida di promozione a ' || public.ladder_rank_name(coalesce(v_tier, 1) + 1)), p_request_id, 'ladder');
  perform set_config('tempio.ladder_promo', '', true);
  return v_id;
end $function$

;
CREATE OR REPLACE FUNCTION public.ladder_find(p_format text, p_promo boolean, p_request_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v uuid := auth.uid(); mt smallint; me_elo integer; opp uuid; v_id uuid; start_elo integer := coalesce(public._setting('ladder_start_elo'), 1000);
begin
  perform public._require_module('ladder');
  if v is null then raise exception 'Accesso richiesto'; end if;
  if p_format is null or p_format not in ('Advanced','Edison') then raise exception 'Formato non valido'; end if;
  select m.id, m.opponent_id into v_id, opp from public.ladder_matches m where m.challenger_id = v and m.client_request_id = p_request_id;
  if found then return jsonb_build_object('id', v_id, 'opponent', opp); end if;
  select tier into mt from public.ladder_ranks where user_id = v and format = p_format;
  if mt is null then raise exception 'Iscriviti prima alla Ladder %', p_format; end if;
  select coalesce((select elo from public.ladder_ratings where user_id = v and format = p_format), start_elo) into me_elo;
  select k.user_id into opp
  from public.ladder_ranks k join public.profiles p on p.id = k.user_id
  left join public.ladder_ratings r on r.user_id = k.user_id and r.format = k.format
  where k.format = p_format and k.user_id <> v and not p.suspended
    and (not coalesce(p_promo, false) or k.tier = mt)
    and not exists (select 1 from public.ladder_matches m where m.status in ('pending','accepted','reported','disputed')
                      and least(m.challenger_id, m.opponent_id) = least(v, k.user_id) and greatest(m.challenger_id, m.opponent_id) = greatest(v, k.user_id))
    and not exists (select 1 from public.ladder_matches m where m.status in ('declined','expired','cancelled') and coalesce(m.responded_at, m.created_at) > clock_timestamp() - interval '24 hours'
                      and least(m.challenger_id, m.opponent_id) = least(v, k.user_id) and greatest(m.challenger_id, m.opponent_id) = greatest(v, k.user_id))
    and (select count(*) from public.ladder_matches m where k.user_id in (m.challenger_id, m.opponent_id) and m.status in ('pending','accepted')) < 4
  order by abs(k.tier - mt) * 300 + abs(coalesce(r.elo, start_elo) - me_elo)
           + least(60, extract(epoch from clock_timestamp() - coalesce(r.last_match_at, k.joined_at)) / 86400) * 6 + random() * 40
           + 150 * (select count(*) from public.ladder_matches m where m.status = 'closed' and m.closed_at > clock_timestamp() - interval '24 hours'
                      and least(m.challenger_id, m.opponent_id) = least(v, k.user_id) and greatest(m.challenger_id, m.opponent_id) = greatest(v, k.user_id))
  limit 1;
  if opp is null then
    raise exception '%', case when coalesce(p_promo, false) then 'Nessun duellante del tuo rango disponibile ora: riprova più tardi'
                              else 'Nessun avversario disponibile ora: riprova più tardi o invita un amico' end; end if;
  perform set_config('tempio.ladder_matched', '1', true);
  if coalesce(p_promo, false) then v_id := public.ladder_promo_challenge(opp, p_format, null, p_request_id);
  else v_id := public.ladder_challenge(opp, p_format, 'Abbinamento automatico del Tempio', p_request_id, 'ladder'); end if;
  perform set_config('tempio.ladder_matched', '', true);
  return jsonb_build_object('id', v_id, 'opponent', opp);
end $function$

;

drop trigger if exists ladder_rank_on_close on public.ladder_matches;
create trigger ladder_rank_on_close after update of status on public.ladder_matches for each row execute function public._trg_ladder_rank_close();
alter table public.ladder_ratings drop column if exists peak_elo, drop column if exists run_wins, drop column if exists run_draws, drop column if exists run_losses;
drop function if exists public.ladder_tier(integer);
drop function if exists public.ladder_band_min(integer);
drop function if exists public._is_staff();
update public.ladder_ranks set tier = 1, points = 0, loss_streak = 0, updated_at = now();
select public._ladder_rebuild('Advanced'); select public._ladder_rebuild('Edison');
commit;
