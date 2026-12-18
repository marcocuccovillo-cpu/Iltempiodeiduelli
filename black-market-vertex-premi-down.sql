-- =====================================================================
-- ANNULLA LA MIGRAZIONE 069 (premi VERTEX). Si può rieseguire.
-- ATTENZIONE: cancella badge, vetrine, obiettivi e riscossioni, Albo d'oro e premi fisici.
-- I BC già pagati restano nei saldi e nel registro contabile, perché il registro non si cancella.
-- Per lo stesso motivo il tipo «vx_reward» resta tra i movimenti ammessi.
-- La RUN (068) resta com'è.
-- =====================================================================
begin;
drop trigger if exists vx_on_run_match on public.run_matches;
drop trigger if exists vx_on_run_tournament on public.run_tournaments;
drop trigger if exists vx_on_ladder_close on public.ladder_matches;
drop function if exists public._trg_vx_run();
drop function if exists public._trg_vx_ladder();
drop function if exists public.vx_set_showcase(uuid, uuid);
drop function if exists public.vx_objectives_mine();
drop function if exists public.vx_objective_claim(uuid);
drop function if exists public.vx_records();
drop function if exists public.admin_vx_objective_save(uuid, text, text, text, integer, text, integer, integer, boolean, integer, text);
drop function if exists public.admin_vx_prize_save(uuid, text, text, text, text, integer, integer, boolean, text);
drop function if exists public.admin_vx_prize_winner(uuid, uuid, text, boolean, text);
drop function if exists public.admin_vx_award(uuid, text, text);
drop function if exists public.admin_vx_award_revoke(uuid, text);
drop function if exists public._vx_check(uuid);
drop function if exists public._vx_metric(uuid, text, text, timestamptz);
drop function if exists public._vx_award(uuid, text, integer, text, jsonb, uuid);
drop view if exists public.vx_showcase_v;
drop view if exists public.vx_awards_v;
drop view if exists public.vx_hall_v;
drop table if exists public.vx_showcase;
drop table if exists public.vx_awards;
drop table if exists public.vx_badges;
drop table if exists public.vx_objective_claims;
drop table if exists public.vx_objectives;
drop table if exists public.vx_hall;
drop table if exists public.vx_prizes;
delete from public.system_settings where key in ('season_min_matches','season_hall_size','season_prize_1','season_prize_2','season_prize_3','season_prize_top10');

-- nuova stagione come nella 068 (senza premi di fine stagione)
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
drop function if exists public._vx_season_close();
drop function if exists public._vx_season();
drop function if exists public._vx_since();
revoke all on function public._ladder_new_season() from public, anon, authenticated;
commit;
