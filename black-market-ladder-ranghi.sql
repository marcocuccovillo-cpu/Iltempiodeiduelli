-- =====================================================================
-- MIGRAZIONE 063 — LADDER A RANGHI
-- Da eseguire in Supabase (SQL Editor) DOPO tutte le migrazioni precedenti (ultima: 062, black-market-avventura-rimuovi.sql).
--
-- 1. ISCRIZIONE: ogni duellante si iscrive alla Ladder di un formato (Advanced, Edison) con ladder_join. Si parte da Recluta.
--    Chi ha già giocato in Ladder viene iscritto in automatico, da Recluta, nei formati in cui ha giocato.
--    Si sfida e si viene sfidati solo tra iscritti allo stesso formato.
-- 2. SEI RANGHI per formato: Recluta, Duellante, Veterano, Campione, Maestro, Leggenda.
--    * Ogni vittoria nel rango vale un punto (massimo 3, impostazione ladder_rank_wins).
--    * Con 3 punti si sblocca la SFIDA DI PROMOZIONE contro un giocatore dello stesso rango:
--      se lo sfidante vince sale di rango e riparte da 0 punti; se perde torna a 2 punti.
--    * Ogni sconfitta toglie un punto. A 0 punti, 3 sconfitte di fila (ladder_rank_demote) fanno scendere di un rango.
--    * Le partite contano per il rango solo tra ranghi vicini (differenza massima ladder_rank_gap = 1); l'Elo conta sempre.
--    * Pareggi: nessun cambiamento.
-- 3. ABBINAMENTO AUTOMATICO: ladder_find sceglie subito, tra gli iscritti, l'avversario più simile (rango, Elo nascosto, attività)
--    e gli manda la sfida, che può accettare o rifiutare come le altre. Chi ha rifiutato nelle ultime 24 ore non viene riproposto;
--    chi hai appena affrontato passa in fondo alla lista.
-- 4. L'Elo resta, nascosto, per abbinare e per ordinare la classifica dentro ogni rango.
-- 5. Se un amministratore annulla un match già chiuso, i ranghi tornano com'erano (se nel frattempo non sono cambiati).
--
-- Garanzie: non cancella dati; la chiusura dei match, l'Elo, i premi e le scommesse non cambiano (i ranghi si aggiornano con un
-- trigger dopo la chiusura). Si può rieseguire. Annullamento: black-market-ladder-ranghi-down.sql.
-- Test (solo su un progetto di prova vuoto): black-market-ladder-ranghi-test.sql.
-- =====================================================================
begin;

do $$ begin
  if to_regclass('public.ladder_matches') is null or to_regclass('public.ladder_ratings') is null or to_regprocedure('public._notify(uuid,text,text,text,text,text,uuid)') is null then
    raise exception 'Prima esegui le migrazioni della Ladder e delle notifiche. Non è stato modificato nulla.';
  end if;
end $$;

insert into public.system_settings (key, value_int, description) values
 ('ladder_rank_wins', 3, 'Ladder a ranghi: vittorie nel rango per sbloccare la sfida di promozione'),
 ('ladder_rank_demote', 3, 'Ladder a ranghi: sconfitte di fila a 0 punti per scendere di rango'),
 ('ladder_rank_gap', 1, 'Ladder a ranghi: differenza massima di rango perché una partita conti per il rango')
on conflict (key) do nothing;

-- ---------- tabelle ----------
create table if not exists public.ladder_ranks (
  user_id uuid not null references public.profiles(id) on delete restrict,
  format text not null check (format in ('Advanced','Edison')),
  tier smallint not null default 1 check (tier between 1 and 6),
  points smallint not null default 0 check (points between 0 and 20),
  loss_streak smallint not null default 0 check (loss_streak between 0 and 100),
  promotions integer not null default 0,
  joined_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (user_id, format)
);
create table if not exists public.ladder_rank_log (
  id bigserial primary key,
  match_id uuid not null references public.ladder_matches(id),
  user_id uuid not null references public.profiles(id),
  format text not null,
  event text not null check (event in ('win','loss','draw','nocount','promo','promo_fail','demote')),
  tier_before smallint not null, points_before smallint not null, streak_before smallint not null,
  tier_after smallint not null, points_after smallint not null, streak_after smallint not null,
  reverted boolean not null default false,
  created_at timestamptz not null default clock_timestamp(),
  unique (match_id, user_id)
);
alter table public.ladder_matches add column if not exists promo boolean not null default false;
alter table public.ladder_matches add column if not exists matched boolean not null default false;

alter table public.ladder_ranks enable row level security;
alter table public.ladder_rank_log enable row level security;
drop policy if exists ladder_ranks_read on public.ladder_ranks;
create policy ladder_ranks_read on public.ladder_ranks for select to authenticated using (public._module_on('ladder') or public.is_admin());
drop policy if exists ladder_rank_log_read on public.ladder_rank_log;
create policy ladder_rank_log_read on public.ladder_rank_log for select to authenticated using (public._module_on('ladder') or public.is_admin());
revoke all on public.ladder_ranks, public.ladder_rank_log from public, anon, authenticated;
grant select on public.ladder_ranks, public.ladder_rank_log to authenticated;

-- chi ha già giocato parte da Recluta nei formati in cui ha giocato
insert into public.ladder_ranks (user_id, format) select user_id, format from public.ladder_ratings on conflict do nothing;

-- nuove notifiche: rango cambiato, promozione sbloccata
do $$ declare d text; ks text[]; begin
  select pg_get_constraintdef(oid) into d from pg_constraint where conname = 'notifications_kind_check' and conrelid = 'public.notifications'::regclass;
  select array_agg(distinct m[1]) into ks from regexp_matches(coalesce(d, ''), '([a-z][a-z_]+)', 'g') m where m[1] not in ('check','kind','any','array','text');
  ks := array(select distinct k from unnest(coalesce(ks, '{}') || array['ladder_rank','ladder_promo_ready'] || coalesce((select array_agg(distinct kind) from public.notifications), '{}')) k order by 1);
  alter table public.notifications drop constraint if exists notifications_kind_check;
  execute format('alter table public.notifications add constraint notifications_kind_check check (kind = any (%L::text[]))', ks);
end $$;

create or replace function public.ladder_rank_name(p_tier integer) returns text language sql immutable as $$
  select (array['Recluta','Duellante','Veterano','Campione','Maestro','Leggenda'])[greatest(1, least(6, p_tier))] $$;

-- ---------- classifica a ranghi (l'Elo serve solo a ordinare dentro il rango) ----------
create or replace view public.ladder_rank_standings_v as
  select k.user_id, p.nickname, p.avatar, k.format, k.tier, public.ladder_rank_name(k.tier) as rank_name, k.points, k.loss_streak, k.promotions,
         coalesce(r.wins, 0) as wins, coalesce(r.draws, 0) as draws, coalesce(r.losses, 0) as losses,
         (coalesce(r.wins, 0) + coalesce(r.draws, 0) + coalesce(r.losses, 0))::integer as matches, r.last_match_at, k.joined_at,
         rank() over (partition by k.format order by k.tier desc, k.points desc, coalesce(r.elo, 0) desc, coalesce(r.wins, 0) desc, p.nickname)::integer as position
  from public.ladder_ranks k join public.profiles p on p.id = k.user_id
  left join public.ladder_ratings r on r.user_id = k.user_id and r.format = k.format
  where not p.suspended and public._module_on('ladder');
revoke all on public.ladder_rank_standings_v from public, anon, authenticated;
grant select on public.ladder_rank_standings_v to authenticated;

-- ---------- iscrizione ----------
create or replace function public.ladder_join(p_format text) returns jsonb language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  perform public._require_module('ladder');
  v := public._need_role(array['user','organizer','moderator','admin']::public.app_role[]);
  if p_format is null or p_format not in ('Advanced','Edison') then raise exception 'Formato non valido'; end if;
  insert into public.ladder_ranks (user_id, format) values (v, p_format) on conflict do nothing;
  perform public._audit(v, 'ladder_join', 'ladder_rank', v::text, null, jsonb_build_object('format', p_format), null);
  return (select to_jsonb(s) from public.ladder_rank_standings_v s where s.user_id = v and s.format = p_format);
end $$;

-- ---------- controlli e segni alla creazione di una sfida ----------
create or replace function public._trg_ladder_rank_insert() returns trigger language plpgsql security definer set search_path = public as $$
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
end $$;
drop trigger if exists ladder_rank_on_insert on public.ladder_matches;
create trigger ladder_rank_on_insert before insert on public.ladder_matches for each row execute function public._trg_ladder_rank_insert();

-- ---------- sfida di promozione ----------
create or replace function public.ladder_promo_challenge(p_opponent uuid, p_format text, p_message text, p_request_id text) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_tier smallint;
begin
  select tier into v_tier from public.ladder_ranks where user_id = auth.uid() and format = p_format;
  perform set_config('tempio.ladder_promo', '1', true);
  v_id := public.ladder_challenge(p_opponent, p_format, coalesce(nullif(btrim(p_message), ''), 'Sfida di promozione a ' || public.ladder_rank_name(coalesce(v_tier, 1) + 1)), p_request_id, 'ladder');
  perform set_config('tempio.ladder_promo', '', true);
  return v_id;
end $$;

-- ---------- abbinamento automatico: l'avversario più simile riceve subito la sfida ----------
create or replace function public.ladder_find(p_format text, p_promo boolean, p_request_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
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
end $$;

-- ---------- aggiornamento dei ranghi a match chiuso (e ripristino se il match viene annullato) ----------
create or replace function public._ladder_rank_apply(p_match uuid, p_user uuid, p_format text, p_outcome text, p_opp_tier smallint, p_promo_role text)
returns void language plpgsql security definer set search_path = public as $$
declare k public.ladder_ranks%rowtype; need integer := coalesce(public._setting('ladder_rank_wins'), 3);
  dem integer := coalesce(public._setting('ladder_rank_demote'), 3); gap integer := coalesce(public._setting('ladder_rank_gap'), 1);
  t smallint; pt smallint; ls smallint; ev text;
begin
  insert into public.ladder_ranks (user_id, format) values (p_user, p_format) on conflict do nothing;
  select * into k from public.ladder_ranks where user_id = p_user and format = p_format for update;
  t := k.tier; pt := k.points; ls := k.loss_streak;
  if p_outcome = 'draw' then ev := 'draw';
  elsif p_promo_role = 'challenger' then
    if p_outcome = 'win' then t := least(6, t + 1); pt := 0; ls := 0; ev := 'promo';
    else pt := greatest(0, need - 1); ls := 0; ev := 'promo_fail'; end if;
  elsif p_promo_role is null and abs(k.tier - coalesce(p_opp_tier, k.tier)) > gap then ev := 'nocount';
  elsif p_outcome = 'win' then pt := least(need, pt + 1); ls := 0; ev := 'win';
  else
    if pt > 0 then pt := pt - 1; ev := 'loss';
    else ls := ls + 1; ev := 'loss';
      if ls >= dem and t > 1 then t := t - 1; pt := 0; ls := 0; ev := 'demote'; end if;
    end if;
  end if;
  update public.ladder_ranks set tier = t, points = pt, loss_streak = ls, promotions = promotions + (ev = 'promo')::integer, updated_at = now()
    where user_id = p_user and format = p_format;
  insert into public.ladder_rank_log (match_id, user_id, format, event, tier_before, points_before, streak_before, tier_after, points_after, streak_after)
    values (p_match, p_user, p_format, ev, k.tier, k.points, k.loss_streak, t, pt, ls) on conflict (match_id, user_id) do nothing;
  begin
    if ev = 'promo' then
      perform public._notify(p_user, 'ladder_rank', '🏆 Promosso a ' || public.ladder_rank_name(t) || '!', format('Hai vinto la sfida di promozione in %s. Ora sei %s.', p_format, public.ladder_rank_name(t)), 'index.html#/classifica', 'ladder_match', p_match);
    elsif ev = 'demote' then
      perform public._notify(p_user, 'ladder_rank', 'Sei sceso a ' || public.ladder_rank_name(t), format('%s sconfitte di fila in %s. Rifatti con tre vittorie!', dem, p_format), 'index.html#/classifica', 'ladder_match', p_match);
    elsif ev = 'win' and pt >= need and k.points < need and t < 6 then
      perform public._notify(p_user, 'ladder_promo_ready', '⭐ Sfida di promozione sbloccata', format('Hai %s vittorie da %s in %s: sfida un duellante del tuo rango per salire a %s.', need, public.ladder_rank_name(t), p_format, public.ladder_rank_name(t + 1)), 'index.html#/sfide', 'ladder_match', p_match);
    end if;
  exception when others then raise warning 'notifica rango non inviata: %', sqlerrm; end;
end $$;

create or replace function public._trg_ladder_rank_close() returns trigger language plpgsql security definer set search_path = public as $$
declare tc smallint; to_ smallint; l record;
begin
  if new.kind not in ('ladder','both') then return null; end if;
  if new.status = 'closed' and old.status is distinct from 'closed' then
    select tier into tc from public.ladder_ranks where user_id = new.challenger_id and format = new.format;
    select tier into to_ from public.ladder_ranks where user_id = new.opponent_id and format = new.format;
    perform 1 from public.ladder_ranks where user_id in (new.challenger_id, new.opponent_id) and format = new.format order by user_id for update;
    perform public._ladder_rank_apply(new.id, new.challenger_id, new.format,
      case new.reported_result when 'challenger' then 'win' when 'opponent' then 'loss' else 'draw' end, to_, case when new.promo then 'challenger' end);
    perform public._ladder_rank_apply(new.id, new.opponent_id, new.format,
      case new.reported_result when 'opponent' then 'win' when 'challenger' then 'loss' else 'draw' end, tc, case when new.promo then 'defender' end);
  elsif new.status = 'voided' and old.status = 'closed' then
    for l in select * from public.ladder_rank_log where match_id = new.id and not reverted loop
      update public.ladder_ranks set tier = l.tier_before, points = l.points_before, loss_streak = l.streak_before,
             promotions = promotions - (l.event = 'promo')::integer, updated_at = now()
       where user_id = l.user_id and format = l.format and tier = l.tier_after and points = l.points_after and loss_streak = l.streak_after;
      if found then update public.ladder_rank_log set reverted = true where id = l.id; end if;
    end loop;
  end if;
  return null;
end $$;
drop trigger if exists ladder_rank_on_close on public.ladder_matches;
create trigger ladder_rank_on_close after update of status on public.ladder_matches for each row execute function public._trg_ladder_rank_close();

revoke all on function public._trg_ladder_rank_insert(), public._trg_ladder_rank_close(), public._ladder_rank_apply(uuid, uuid, text, text, smallint, text) from public, anon, authenticated;
revoke all on function public.ladder_join(text), public.ladder_promo_challenge(uuid, text, text, text), public.ladder_find(text, boolean, text) from public, anon;
grant execute on function public.ladder_join(text), public.ladder_promo_challenge(uuid, text, text, text), public.ladder_find(text, boolean, text), public.ladder_rank_name(integer) to authenticated;

commit;
