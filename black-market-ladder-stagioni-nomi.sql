-- =====================================================================
-- MIGRAZIONE 067: nome delle stagioni della Ladder. Si può rieseguire.
-- Eseguire dopo black-market-ladder-stagione.sql (066).
-- 1. Tabella ladder_seasons: numero, nome, inizio. Leggibile da tutti (anche dalla schermata di accesso).
-- 2. La stagione già aperta dalla 066 diventa la «Stagione 1 · Genesi» (il nome si cambia dal pannello).
-- 3. admin_ladder_new_season(nome, motivazione): apre la stagione successiva col suo nome
--    (la vecchia versione con la sola motivazione resta e la chiama «Stagione N»).
-- 4. admin_ladder_season_rename(nome, motivazione): rinomina la stagione in corso.
-- Nulla di ciò che c'è già viene azzerato da questa migrazione.
-- =====================================================================
begin;

create table if not exists public.ladder_seasons (
  number integer primary key check (number > 0),
  name text not null check (char_length(name) between 2 and 32),
  started_at timestamptz not null,
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now()
);
alter table public.ladder_seasons enable row level security;
drop policy if exists ladder_seasons_read on public.ladder_seasons;
create policy ladder_seasons_read on public.ladder_seasons for select to anon, authenticated using (true);
grant select on public.ladder_seasons to anon, authenticated;

-- la stagione già in corso (aperta dalla 066) è la prima
insert into public.ladder_seasons (number, name, started_at)
select 1, 'Genesi', case when coalesce(public._setting('ladder_season_start'), 0) > 0 then to_timestamp(public._setting('ladder_season_start')) else now() end
where not exists (select 1 from public.ladder_seasons);

create or replace function public._season_name(p_name text) returns text language plpgsql immutable as $$
declare n text := regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g');
begin
  if char_length(n) < 2 or char_length(n) > 32 then raise exception 'Il nome della stagione deve avere da 2 a 32 caratteri'; end if;
  return n;
end $$;

create or replace function public.admin_ladder_new_season(p_name text, p_reason text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['admin']::public.app_role[]); n text := public._season_name(p_name); r jsonb; nr integer;
begin
  if p_reason is null or char_length(btrim(p_reason)) < 5 then raise exception 'Motivazione obbligatoria'; end if;
  perform 1 from public.ladder_seasons for update;
  r := public._ladder_new_season();
  nr := coalesce((select max(number) from public.ladder_seasons), 0) + 1;
  insert into public.ladder_seasons (number, name, started_at, created_by) values (nr, n, to_timestamp(public._setting('ladder_season_start')), v);
  r := r || jsonb_build_object('number', nr, 'name', n);
  perform public._audit(v, 'ladder_new_season', 'ladder_season', nr::text, null, r, btrim(p_reason));
  return r;
end $$;

-- versione precedente (solo motivazione): nome automatico
create or replace function public.admin_ladder_new_season(p_reason text) returns jsonb
language sql security definer set search_path = public as $$
  select public.admin_ladder_new_season('Stagione ' || (coalesce((select max(number) from public.ladder_seasons), 0) + 1), p_reason) $$;

create or replace function public.admin_ladder_season_rename(p_name text, p_reason text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['admin']::public.app_role[]); n text := public._season_name(p_name); s public.ladder_seasons%rowtype;
begin
  if p_reason is null or char_length(btrim(p_reason)) < 5 then raise exception 'Motivazione obbligatoria'; end if;
  select * into s from public.ladder_seasons order by number desc limit 1 for update;
  if not found then raise exception 'Nessuna stagione aperta'; end if;
  update public.ladder_seasons set name = n where number = s.number;
  perform public._audit(v, 'ladder_season_rename', 'ladder_season', s.number::text, jsonb_build_object('name', s.name), jsonb_build_object('name', n), btrim(p_reason));
  return jsonb_build_object('number', s.number, 'name', n);
end $$;

revoke all on function public.admin_ladder_new_season(text, text), public.admin_ladder_new_season(text), public.admin_ladder_season_rename(text, text) from public, anon;
grant execute on function public.admin_ladder_new_season(text, text), public.admin_ladder_new_season(text), public.admin_ladder_season_rename(text, text) to authenticated;
commit;
