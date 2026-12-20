-- =====================================================================
-- MIGRAZIONE 071: eliminare un torneo RUN avviato per sbaglio.
-- Si può rieseguire. Esegui nel SQL Editor di Supabase dopo la 070 (black-market-run-settimanali.sql).
--
-- Il duellante può eliminare un suo torneo finché è aperto (fino alle 6:00 del giorno dopo), anche con partite già inserite:
-- il torneo e le sue partite passano allo stato «removed» (non si cancella nulla dal database, resta nel registro),
-- l'Elo viene ricalcolato come se non fossero mai esistiti e il torneo non conta più nel limite di tornei al giorno.
-- Le segnalazioni aperte su quel torneo vengono archiviate. Dopo la chiusura serve lo staff (annullamento).
--
-- Annullamento: black-market-run-elimina-down.sql. Test (solo su un database di prova vuoto): black-market-run-elimina-test.sql.
-- =====================================================================
begin;

do $$ begin
  if to_regclass('public.run_weeklies') is null then
    raise exception 'Prima esegui la migrazione 070 (black-market-run-settimanali.sql). Non è stato modificato nulla.';
  end if;
end $$;

alter table public.run_tournaments drop constraint if exists run_tournaments_status_check;
alter table public.run_tournaments add constraint run_tournaments_status_check check (status in ('active','annulled','removed'));

create or replace function public.run_tournament_delete(p_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v uuid; t public.run_tournaments%rowtype; n integer; e integer;
begin
  perform public._require_module('ladder');
  v := public._need_role(array['user','organizer','admin']::public.app_role[]);
  select * into t from public.run_tournaments where id = p_id for update;
  if not found or t.user_id <> v or t.status = 'removed' then raise exception 'Torneo non trovato'; end if;
  if t.status <> 'active' then raise exception 'Questo torneo è stato annullato dallo staff'; end if;
  if not public._run_open(t.played_on) then raise exception 'Il torneo è chiuso: per toglierlo chiedi allo staff'; end if;
  update public.run_matches set status = 'removed' where tournament_id = p_id and status = 'active';
  get diagnostics n = row_count;
  update public.run_tournaments set status = 'removed' where id = p_id;
  update public.run_reports set status = 'dismissed', handled_by = v, handled_at = now(), handled_reason = 'Torneo eliminato dal giocatore'
    where tournament_id = p_id and status = 'open';
  if n > 0 then perform public._ladder_rebuild(t.format); end if;
  select elo into e from public.ladder_ratings where user_id = v and format = t.format;
  perform public._audit(v, 'run_tournament_delete', 'run_tournament', p_id::text, to_jsonb(t), jsonb_build_object('matches_removed', n), null);
  return jsonb_build_object('removed', p_id, 'matches', n, 'elo', e, 'format', t.format);
end $$;

-- un torneo eliminato non conta nel limite di tornei al giorno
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
  select count(*) into n from public.run_tournaments where user_id = v and played_on = td and status <> 'removed';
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

revoke all on function public.run_tournament_delete(uuid), public.run_tournament_create(text, text, text, text, integer, text, uuid) from public, anon;
grant execute on function public.run_tournament_delete(uuid), public.run_tournament_create(text, text, text, text, integer, text, uuid) to authenticated;

commit;
