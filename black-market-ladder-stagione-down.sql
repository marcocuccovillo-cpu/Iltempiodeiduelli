-- =====================================================================
-- ANNULLA LA MIGRAZIONE 066 (stagioni). Si può rieseguire.
-- Toglie l'impostazione e le funzioni e ricalcola vittorie, sconfitte ed Elo su TUTTE le partite.
-- I ranghi NON tornano com'erano prima dell'azzeramento (restano quelli attuali).
-- =====================================================================
begin;
drop function if exists public.admin_ladder_new_season(text);
drop function if exists public._ladder_new_season();
delete from public.system_settings where key = 'ladder_season_start';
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
begin
  if p_format not in ('Advanced','Edison') then return; end if;
  perform set_config('app.ladder_correct', 'on', true);          -- aggiorna le variazioni mostrate nei match chiusi (il guardiano lo consente solo qui)
  perform 1 from public.ladder_ratings where format = p_format order by user_id for update;
  update public.ladder_ratings set elo = st, wins = 0, draws = 0, losses = 0, last_match_at = null where format = p_format;
  delete from public.event_match_elo where format = p_format;
  for m in
    select 'ladder'::text as src, lm.id, null::uuid as ev, lm.challenger_id as pa, lm.opponent_id as pb, lm.reported_result as res, lm.closed_at as t
      from public.ladder_matches lm
     where lm.status = 'closed' and lm.format = p_format and lm.kind in ('ladder','both')
    union all
    select 'event'::text, mt.id, mt.event_id, mt.player_a, mt.player_b, case when mt.winner_id = mt.player_a then 'challenger' else 'opponent' end, mt.verified_at
      from public.matches mt join public.events ev on ev.id = mt.event_id
     where sw and ev.event_format = 'swiss' and ev.event_status <> 'cancelled' and mt.status = 'verified' and mt.winner_id is not null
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
end $function$;
select public._ladder_rebuild('Advanced'); select public._ladder_rebuild('Edison');
commit;
