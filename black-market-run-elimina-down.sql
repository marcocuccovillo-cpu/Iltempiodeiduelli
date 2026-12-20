-- =====================================================================
-- ANNULLA LA MIGRAZIONE 071. I tornei eliminati dai giocatori diventano «annullati» (restano fuori da Elo e statistiche).
-- =====================================================================
begin;
drop function if exists public.run_tournament_delete(uuid);
update public.run_tournaments set status = 'annulled', annulled_reason = coalesce(annulled_reason, 'Eliminato dal giocatore') where status = 'removed';
alter table public.run_tournaments drop constraint if exists run_tournaments_status_check;
alter table public.run_tournaments add constraint run_tournaments_status_check check (status in ('active','annulled'));
create or replace function public.run_tournament_create(p_format text, p_store text, p_name text, p_deck text, p_players integer, p_request_id text, p_weekly uuid default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v uuid; t public.run_tournaments%rowtype; n integer; w public.run_weeklies%rowtype; td date := public._run_today();
begin
  perform public._require_module('ladder');
  v := public._need_role(array['user','organizer','admin']::public.app_role[]);
  if p_request_id is null or char_length(p_request_id) < 8 or char_length(p_request_id) > 64 then raise exception 'Richiesta non valida'; end if;
  select * into t from public.run_tournaments where user_id = v and client_request_id = p_request_id;
  if found then return to_jsonb(t); end if;
  if p_weekly is not null then                              -- negozio, nome e formato arrivano dal torneo fisso
    select * into w from public.run_weeklies where id = p_weekly;
    if not found or not w.active then raise exception 'Torneo settimanale non trovato'; end if;
    if extract(isodow from td)::integer <> w.weekday or exists (select 1 from public.run_weekly_skips where weekly_id = w.id and play_on = td) then
      raise exception 'Oggi questo torneo settimanale non si gioca';
    end if;
    if exists (select 1 from public.run_tournaments where user_id = v and weekly_id = w.id and played_on = td and status = 'active') then
      raise exception 'Hai già registrato questo torneo oggi';
    end if;
    p_format := w.format; p_store := w.store; p_name := w.name;
  end if;
  if p_format is null or p_format not in ('Advanced','Edison') then raise exception 'Formato non valido: Advanced o Edison'; end if;
  if char_length(btrim(coalesce(p_store, ''))) < 2 then raise exception 'Scrivi il nome del negozio'; end if;
  if char_length(btrim(coalesce(p_deck, ''))) < 2 then raise exception 'Scrivi il deck che hai giocato'; end if;
  if p_players is not null and (p_players < 2 or p_players > 512) then raise exception 'Numero di partecipanti non valido'; end if;
  perform 1 from public.profiles where id = v for update;
  select count(*) into n from public.run_tournaments where user_id = v and played_on = td;
  if n >= coalesce(public._setting('run_max_day'), 2) then raise exception 'Hai già registrato % tornei oggi', n; end if;
  insert into public.ladder_ranks (user_id, format) values (v, p_format) on conflict do nothing;   -- chi gioca RUN entra in classifica
  insert into public.run_tournaments (user_id, format, store, name, deck, played_on, players, client_request_id, weekly_id)
    values (v, p_format, left(btrim(p_store), 60), nullif(left(btrim(coalesce(p_name, '')), 60), ''), left(btrim(p_deck), 60), td, p_players, p_request_id, p_weekly)
    returning * into t;
  if p_weekly is not null then                              -- ha giocato: conta nell'affluenza anche se non si era iscritto
    insert into public.run_weekly_signups (weekly_id, play_on, user_id) values (p_weekly, td, v) on conflict do nothing;
  end if;
  perform public._audit(v, 'run_tournament_create', 'run_tournament', t.id::text, null, to_jsonb(t), null);
  return to_jsonb(t);
end $$;
revoke all on function public.run_tournament_create(text, text, text, text, integer, text, uuid) from public, anon;
grant execute on function public.run_tournament_create(text, text, text, text, integer, text, uuid) to authenticated;
commit;
