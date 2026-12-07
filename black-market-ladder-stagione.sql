-- =====================================================================
-- MIGRAZIONE 066: stagioni della Ladder e azzeramento. Si può rieseguire (ma ogni esecuzione AZZERA di nuovo).
-- Eseguire dopo black-market-ladder-ranghi.sql (063) e black-market-ranghi-nomi.sql (065).
-- 1. Nuova impostazione ladder_season_start: inizio della stagione in corso (secondi Unix).
--    Da quel momento contano solo le partite chiuse dopo: vittorie, pareggi, sconfitte ed Elo nascosto
--    (anche quando un amministratore corregge o annulla un risultato e tutto viene ricalcolato).
-- 2. _ladder_new_season(): apre una nuova stagione ADESSO
--    - vittorie, pareggi, sconfitte azzerati, Elo nascosto all'Elo iniziale;
--    - tutti gli iscritti tornano Sentinella con 0 punti, 0 sconfitte di fila, 0 promozioni;
--    - le sfide di promozione ancora aperte diventano sfide normali;
--    - lo storico dei ranghi della stagione chiusa non si annulla più (segnato come chiuso).
--    Nulla viene cancellato: partite, premi in BC, scommesse e saldi restano come sono.
-- 3. admin_ladder_new_season(motivazione): la stessa cosa dal pannello amministratore, con audit.
-- 4. In fondo: AZZERAMENTO IMMEDIATO (prima stagione della Ladder a ranghi).
-- =====================================================================
begin;

insert into public.system_settings (key, value_int, description) values
 ('ladder_season_start', 0, 'Ladder: inizio della stagione in corso (secondi Unix): contano solo le partite chiuse da quel momento')
on conflict (key) do nothing;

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
end $function$;

create or replace function public._ladder_new_season() returns jsonb
language plpgsql security definer set search_path = public as $$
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
end $$;
revoke all on function public._ladder_new_season() from public, anon, authenticated;

create or replace function public.admin_ladder_new_season(p_reason text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['admin']::public.app_role[]); r jsonb;
begin
  if p_reason is null or char_length(btrim(p_reason)) < 5 then raise exception 'Motivazione obbligatoria'; end if;
  r := public._ladder_new_season();
  perform public._audit(v, 'ladder_new_season', 'ladder', null, null, r, btrim(p_reason));
  return r;
end $$;
revoke all on function public.admin_ladder_new_season(text) from public, anon;
grant execute on function public.admin_ladder_new_season(text) to authenticated;

-- AZZERAMENTO IMMEDIATO
select public._ladder_new_season();

commit;
