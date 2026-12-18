-- =====================================================================
-- ANNULLA LA MIGRAZIONE 070 (tornei settimanali dei negozi).
-- Toglie tornei settimanali, iscrizioni e date saltate e riporta run_tournament_create com'era nella 068.
-- I tornei RUN già registrati restano (perdono solo il collegamento al torneo settimanale).
-- =====================================================================
begin;
drop view if exists public.run_weeklies_v;
drop function if exists public.admin_run_weekly_skip(uuid, date, boolean, text);
drop function if exists public.admin_run_weekly_save(uuid, text, text, text, integer, text, integer, text, text, boolean, text);
drop function if exists public.run_weekly_join(uuid);
drop function if exists public.run_weekly_leave(uuid);
drop function if exists public._run_weekly_drop(uuid, date, text, text);
drop function if exists public._run_weekly_open(date, time);
drop function if exists public.run_tournament_create(text, text, text, text, integer, text, uuid);
drop index if exists public.run_tournaments_weekly;
alter table public.run_tournaments drop column if exists weekly_id;
drop function if exists public._run_weekly_next(uuid);
drop table if exists public.run_weekly_signups;
drop table if exists public.run_weekly_skips;
drop table if exists public.run_weeklies;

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
revoke all on function public.run_tournament_create(text, text, text, text, integer, text) from public, anon;
grant execute on function public.run_tournament_create(text, text, text, text, integer, text) to authenticated;
commit;
