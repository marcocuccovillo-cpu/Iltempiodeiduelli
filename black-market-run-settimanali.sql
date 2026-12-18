-- =====================================================================
-- MIGRAZIONE 070: tornei settimanali dei negozi.
-- Si può rieseguire. Esegui nel SQL Editor di Supabase dopo la 069 (black-market-vertex-premi.sql).
--
-- 1. TORNEI SETTIMANALI (run_weeklies). Lo staff (amministratori e organizzatori) imposta i tornei fissi dei negozi:
--    negozio, nome, formato, giorno della settimana, ora, posti, quota, note.
--    Un organizzatore modifica solo i tornei che ha creato; l'amministratore tutti.
-- 2. ISCRIZIONI (run_weekly_signups). I duellanti si iscrivono alla prossima data del torneo, fino all'ora d'inizio,
--    e possono ritirarsi fino a quel momento. Tutta la community vede chi viene e quanti saranno.
-- 3. DATE SALTATE (run_weekly_skips). Se una settimana il torneo non si fa (festività, negozio chiuso), lo staff la salta:
--    gli iscritti di quella data ricevono una notifica e la prossima data diventa quella della settimana dopo.
-- 4. RISULTATI. Il giorno del torneo il duellante registra il suo torneo RUN direttamente dal torneo settimanale:
--    negozio, nome e formato arrivano dal torneo fisso (run_tournaments.weekly_id) e l'iscrizione viene confermata.
--    Partite, Elo e badge funzionano come nella RUN normale.
--
-- Garanzie: non tocca tornei, partite, Elo o saldi già esistenti.
-- Annullamento: black-market-run-settimanali-down.sql. Test (solo su un database di prova vuoto): black-market-run-settimanali-test.sql.
-- =====================================================================
begin;

do $$ begin
  if to_regclass('public.vx_badges') is null then
    raise exception 'Prima esegui la migrazione 069 (black-market-vertex-premi.sql). Non è stato modificato nulla.';
  end if;
end $$;

-- ---------- tabelle ----------
create table if not exists public.run_weeklies (
  id uuid primary key default gen_random_uuid(),
  store text not null check (char_length(store) between 2 and 60),
  name text check (name is null or char_length(name) <= 60),
  format text not null check (format in ('Advanced','Edison')),
  weekday smallint not null check (weekday between 1 and 7),          -- 1 = lunedì … 7 = domenica
  start_time time not null,
  capacity integer check (capacity is null or capacity between 2 and 512),
  fee text check (fee is null or char_length(fee) <= 40),
  notes text check (notes is null or char_length(notes) <= 300),
  active boolean not null default true,
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.run_weekly_skips (
  weekly_id uuid not null references public.run_weeklies(id) on delete cascade,
  play_on date not null,
  reason text,
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  primary key (weekly_id, play_on)
);
create table if not exists public.run_weekly_signups (
  weekly_id uuid not null references public.run_weeklies(id) on delete cascade,
  play_on date not null,
  user_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (weekly_id, play_on, user_id)
);
create index if not exists run_weekly_signups_user on public.run_weekly_signups (user_id, play_on);
alter table public.run_tournaments add column if not exists weekly_id uuid references public.run_weeklies(id) on delete set null;
create index if not exists run_tournaments_weekly on public.run_tournaments (weekly_id, played_on);

alter table public.run_weeklies enable row level security;
alter table public.run_weekly_skips enable row level security;
alter table public.run_weekly_signups enable row level security;
drop policy if exists run_weeklies_read on public.run_weeklies;
create policy run_weeklies_read on public.run_weeklies for select to authenticated using (true);
drop policy if exists run_weekly_skips_read on public.run_weekly_skips;
create policy run_weekly_skips_read on public.run_weekly_skips for select to authenticated using (true);
drop policy if exists run_weekly_signups_read on public.run_weekly_signups;
create policy run_weekly_signups_read on public.run_weekly_signups for select to authenticated using (true);   -- la community vede chi viene
revoke all on public.run_weeklies, public.run_weekly_skips, public.run_weekly_signups from public, anon, authenticated;
grant select on public.run_weeklies, public.run_weekly_skips, public.run_weekly_signups to authenticated;

-- ---------- date ----------
-- prossima data del torneo (oggi compreso, fino a mezzanotte), saltando le settimane annullate; null se il torneo non è attivo
create or replace function public._run_weekly_next(p_id uuid) returns date language plpgsql stable security definer set search_path = public as $$
declare w public.run_weeklies%rowtype; t date := public._run_today(); d date; i integer := 0;
begin
  select * into w from public.run_weeklies where id = p_id;
  if not found or not w.active then return null; end if;
  d := t + ((w.weekday - extract(isodow from t)::integer + 7) % 7);
  while i < 26 and exists (select 1 from public.run_weekly_skips where weekly_id = p_id and play_on = d) loop d := d + 7; i := i + 1; end loop;
  return d;
end $$;
-- le iscrizioni a una data restano aperte fino all'ora d'inizio (ora italiana)
create or replace function public._run_weekly_open(p_day date, p_start time) returns boolean language sql stable as $$
  select p_day is not null and (clock_timestamp() at time zone 'Europe/Rome') < p_day + p_start $$;

create or replace view public.run_weeklies_v as
  select w.id, w.store, w.name, w.format, w.weekday, w.start_time, w.capacity, w.fee, w.notes, w.active, w.created_by, w.created_at,
         n.d as next_on,
         public._run_weekly_open(n.d, w.start_time) as signups_open,
         coalesce((select count(*) from public.run_weekly_signups s where s.weekly_id = w.id and s.play_on = n.d), 0)::integer as signups,
         exists (select 1 from public.run_weekly_signups s where s.weekly_id = w.id and s.play_on = n.d and s.user_id = auth.uid()) as me_in,
         l.play_on as last_on, l.cnt as last_count,
         (select array_agg(k.play_on order by k.play_on) from public.run_weekly_skips k where k.weekly_id = w.id and k.play_on >= public._run_today()) as skips
  from public.run_weeklies w
  cross join lateral (select public._run_weekly_next(w.id) as d) n
  left join lateral (select s.play_on, count(*)::integer as cnt from public.run_weekly_signups s
                     where s.weekly_id = w.id and s.play_on < coalesce(n.d, public._run_today() + 1)
                     group by s.play_on order by s.play_on desc limit 1) l on true;
grant select on public.run_weeklies_v to authenticated;

-- ---------- notifiche ----------
do $$ declare d text; ks text[]; begin
  select pg_get_constraintdef(oid) into d from pg_constraint where conname = 'notifications_kind_check' and conrelid = 'public.notifications'::regclass;
  select array_agg(distinct m[1]) into ks from regexp_matches(coalesce(d, ''), '([a-z][a-z_]+)', 'g') m where m[1] not in ('check','kind','any','array','text');
  ks := array(select distinct k from unnest(coalesce(ks, '{}') || array['ladder_weekly_off'] || coalesce((select array_agg(distinct kind) from public.notifications), '{}')) k order by 1);
  alter table public.notifications drop constraint if exists notifications_kind_check;
  execute format('alter table public.notifications add constraint notifications_kind_check check (kind = any (%L::text[]))', ks);
end $$;

-- avvisa e toglie gli iscritti di una data che non si gioca più
create or replace function public._run_weekly_drop(p_id uuid, p_day date, p_title text, p_body text) returns integer
language plpgsql security definer set search_path = public as $$
declare r record; n integer := 0;
begin
  for r in delete from public.run_weekly_signups where weekly_id = p_id and play_on = p_day returning user_id loop
    perform public._notify(r.user_id, 'ladder_weekly_off', p_title, p_body, 'index.html#/run', 'run_weekly', md5(p_id::text || p_day::text || p_title || clock_timestamp()::text)::uuid);
    n := n + 1;
  end loop;
  return n;
end $$;

-- ---------- iscrizioni ----------
create or replace function public.run_weekly_join(p_weekly uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v uuid; w public.run_weeklies%rowtype; d date; n integer;
begin
  perform public._require_module('ladder');
  v := public._need_role(array['user','organizer','admin']::public.app_role[]);
  select * into w from public.run_weeklies where id = p_weekly for update;
  if not found or not w.active then raise exception 'Torneo non trovato'; end if;
  d := public._run_weekly_next(w.id);
  if not public._run_weekly_open(d, w.start_time) then raise exception 'Le iscrizioni sono chiuse: il torneo è già iniziato'; end if;
  if exists (select 1 from public.run_weekly_signups where weekly_id = w.id and play_on = d and user_id = v) then
    return jsonb_build_object('play_on', d, 'signups', (select count(*) from public.run_weekly_signups where weekly_id = w.id and play_on = d));
  end if;
  select count(*) into n from public.run_weekly_signups where weekly_id = w.id and play_on = d;
  if w.capacity is not null and n >= w.capacity then raise exception 'Il torneo è al completo (% posti)', w.capacity; end if;
  insert into public.run_weekly_signups (weekly_id, play_on, user_id) values (w.id, d, v);
  return jsonb_build_object('play_on', d, 'signups', n + 1);
end $$;

create or replace function public.run_weekly_leave(p_weekly uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v uuid; w public.run_weeklies%rowtype; d date;
begin
  perform public._require_module('ladder');
  v := public._need_role(array['user','organizer','admin']::public.app_role[]);
  select * into w from public.run_weeklies where id = p_weekly for update;
  if not found then raise exception 'Torneo non trovato'; end if;
  d := public._run_weekly_next(w.id);
  if not public._run_weekly_open(d, w.start_time) then raise exception 'Il torneo è già iniziato: non puoi più ritirarti'; end if;
  delete from public.run_weekly_signups where weekly_id = w.id and play_on = d and user_id = v;
  return jsonb_build_object('play_on', d, 'signups', (select count(*) from public.run_weekly_signups where weekly_id = w.id and play_on = d));
end $$;

-- ---------- RUN: registrare il torneo dal torneo settimanale ----------
drop function if exists public.run_tournament_create(text, text, text, text, integer, text);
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

-- ---------- staff ----------
create or replace function public.admin_run_weekly_save(p_id uuid, p_store text, p_name text, p_format text, p_weekday integer, p_start text,
  p_capacity integer, p_fee text, p_notes text, p_active boolean, p_reason text) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['organizer','admin']::public.app_role[]); r public.app_role; o public.run_weeklies%rowtype; id_ uuid; st time; d record; td date := public._run_today();
        dn text[] := array['lunedì','martedì','mercoledì','giovedì','venerdì','sabato','domenica'];
begin
  if p_reason is null or char_length(btrim(p_reason)) < 5 then raise exception 'Motivazione obbligatoria'; end if;
  select role into r from public.profiles where id = v;
  if char_length(btrim(coalesce(p_store, ''))) < 2 then raise exception 'Scrivi il nome del negozio'; end if;
  if p_format is null or p_format not in ('Advanced','Edison') then raise exception 'Formato non valido: Advanced o Edison'; end if;
  if p_weekday is null or p_weekday not between 1 and 7 then raise exception 'Giorno della settimana non valido'; end if;
  begin st := p_start::time; exception when others then raise exception 'Ora non valida'; end;
  if st is null then raise exception 'Scrivi l''ora d''inizio'; end if;
  if p_capacity is not null and (p_capacity < 2 or p_capacity > 512) then raise exception 'Numero di posti non valido'; end if;
  if p_notes is not null and char_length(p_notes) > 300 then raise exception 'Note troppo lunghe (massimo 300 caratteri)'; end if;
  if p_id is null then
    insert into public.run_weeklies (store, name, format, weekday, start_time, capacity, fee, notes, active, created_by)
      values (left(btrim(p_store), 60), nullif(left(btrim(coalesce(p_name, '')), 60), ''), p_format, p_weekday, st, p_capacity,
              nullif(left(btrim(coalesce(p_fee, '')), 40), ''), nullif(btrim(coalesce(p_notes, '')), ''), coalesce(p_active, true), v)
      returning id into id_;
    perform public._audit(v, 'run_weekly_create', 'run_weekly', id_::text, null, (select to_jsonb(x) from public.run_weeklies x where x.id = id_), btrim(p_reason));
  else
    select * into o from public.run_weeklies where id = p_id for update;
    if not found then raise exception 'Torneo settimanale non trovato'; end if;
    if r <> 'admin' and o.created_by is distinct from v then raise exception 'Puoi modificare solo i tornei che hai creato tu'; end if;
    update public.run_weeklies set store = left(btrim(p_store), 60), name = nullif(left(btrim(coalesce(p_name, '')), 60), ''), format = p_format,
      weekday = p_weekday, start_time = st, capacity = p_capacity, fee = nullif(left(btrim(coalesce(p_fee, '')), 40), ''),
      notes = nullif(btrim(coalesce(p_notes, '')), ''), active = coalesce(p_active, true), updated_at = now() where id = p_id;
    id_ := p_id;
    -- date future che non si giocano più (torneo sospeso o spostato in un altro giorno): avvisa gli iscritti
    for d in select distinct play_on from public.run_weekly_signups
             where weekly_id = p_id and play_on >= td and (not coalesce(p_active, true) or extract(isodow from play_on)::integer <> p_weekday)
               and not (play_on = td and not public._run_weekly_open(play_on, o.start_time)) loop
      perform public._run_weekly_drop(p_id, d.play_on,
        case when coalesce(p_active, true) then '📅 ' || btrim(p_store) || ': il torneo cambia giorno' else '📅 ' || btrim(p_store) || ': il torneo settimanale è sospeso' end,
        case when coalesce(p_active, true) then 'Ora si gioca ogni ' || dn[p_weekday] || ' alle ' || to_char(st, 'HH24:MI') || '. La tua iscrizione è stata tolta: iscriviti di nuovo.'
             else 'La tua iscrizione è stata tolta.' end);
    end loop;
    perform public._audit(v, 'run_weekly_update', 'run_weekly', id_::text, to_jsonb(o), (select to_jsonb(x) from public.run_weeklies x where x.id = id_), btrim(p_reason));
  end if;
  return id_;
end $$;

-- salta (p_on = true) o ripristina una data
create or replace function public.admin_run_weekly_skip(p_id uuid, p_day date, p_on boolean, p_reason text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['organizer','admin']::public.app_role[]); r public.app_role; w public.run_weeklies%rowtype; n integer := 0;
begin
  if p_reason is null or char_length(btrim(p_reason)) < 5 then raise exception 'Motivazione obbligatoria'; end if;
  select role into r from public.profiles where id = v;
  select * into w from public.run_weeklies where id = p_id for update;
  if not found then raise exception 'Torneo settimanale non trovato'; end if;
  if r <> 'admin' and w.created_by is distinct from v then raise exception 'Puoi modificare solo i tornei che hai creato tu'; end if;
  if p_day is null or p_day < public._run_today() then raise exception 'Si possono saltare solo date future'; end if;
  if extract(isodow from p_day)::integer <> w.weekday then raise exception 'In quella data il torneo non si gioca'; end if;
  if coalesce(p_on, true) then
    insert into public.run_weekly_skips (weekly_id, play_on, reason, created_by) values (p_id, p_day, btrim(p_reason), v) on conflict do nothing;
    n := public._run_weekly_drop(p_id, p_day, '📅 ' || w.store || ': torneo annullato il ' || to_char(p_day, 'DD/MM'),
      'Questa settimana il torneo non si gioca: ' || btrim(p_reason) || '. La tua iscrizione è stata tolta.');
  else
    delete from public.run_weekly_skips where weekly_id = p_id and play_on = p_day;
  end if;
  perform public._audit(v, case when coalesce(p_on, true) then 'run_weekly_skip' else 'run_weekly_unskip' end, 'run_weekly', p_id::text, null,
    jsonb_build_object('play_on', p_day, 'signups_removed', n), btrim(p_reason));
  return jsonb_build_object('play_on', p_day, 'signups_removed', n, 'next_on', public._run_weekly_next(p_id));
end $$;

revoke all on function public._run_weekly_next(uuid), public._run_weekly_open(date, time), public._run_weekly_drop(uuid, date, text, text),
  public.run_weekly_join(uuid), public.run_weekly_leave(uuid), public.run_tournament_create(text, text, text, text, integer, text, uuid),
  public.admin_run_weekly_save(uuid, text, text, text, integer, text, integer, text, text, boolean, text), public.admin_run_weekly_skip(uuid, date, boolean, text) from public, anon;
revoke all on function public._run_weekly_drop(uuid, date, text, text) from authenticated;
grant execute on function public._run_today(), public._run_weekly_next(uuid), public._run_weekly_open(date, time),   -- la vista le usa con i permessi di chi legge
 
  public.run_weekly_join(uuid), public.run_weekly_leave(uuid), public.run_tournament_create(text, text, text, text, integer, text, uuid),
  public.admin_run_weekly_save(uuid, text, text, text, integer, text, integer, text, text, boolean, text), public.admin_run_weekly_skip(uuid, date, boolean, text) to authenticated;

commit;
