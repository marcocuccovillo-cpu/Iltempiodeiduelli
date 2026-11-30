-- =====================================================================================
--  IL TEMPIO DEI DUELLI — BLACK MARKET
--  Migrazione 055: il Black Market diventa «companion» di Yu-Gi-Oh! NEURON (l'app ufficiale Konami per il TCG).
--  NEURON non ha un'API pubblica: niente viene letto dall'app o dall'account Konami. Il Tempio affianca NEURON così:
--
--  1. CARD GAME ID — ogni duellante può salvare il suo Card Game ID (quello che NEURON mostra per il check-in agli OTS).
--     Lo vedono sempre lui, gli organizzatori e gli amministratori (servono per registrare i giocatori agli eventi);
--     gli altri duellanti solo se il proprietario lo rende pubblico.
--  2. EVENTI OTS CON NEURON — un torneo svizzero può avere gli «abbinamenti da NEURON»: l'iscrizione ufficiale, gli abbinamenti
--     e la classifica ufficiale stanno in NEURON; il Tempio non genera accoppiamenti. A ogni turno ogni giocatore indica qui
--     chi ha affrontato (lo legge su NEURON), poi il risultato si registra come in ogni torneo svizzero: uno lo indica,
--     l'altro conferma (o contesta e decide l'organizzatore). I match confermati contano per Elo, taglie e badge.
--     L'organizzatore attiva l'opzione finché le iscrizioni sono aperte e può annotare il codice dell'evento su NEURON.
--     L'organizzatore «apre» i turni come sempre (pulsante del turno successivo): con NEURON il turno si apre vuoto.
--  3. DECK — ogni duellante salva i suoi deck (fino a 30, importati da file .ydk o incollati): la pagina del deck controlla
--     la banlist TCG e i prezzi (dati pubblici di YGOPRODeck, letti dal browser) ed esporta il .ydk da portare in NEURON.
--
--  Tabelle nuove chiuse al browser (si passa solo dalle funzioni). Nessun movimento di BC. Non tocca dati esistenti.
--  La funzione interna _swiss_make_round viene rinominata _swiss_make_round_system e «avvolta»: se in futuro si riesegue
--  black-market-eventi-svizzera.sql, rieseguire anche questa migrazione.
--  Da eseguire DOPO la 032 (black-market-eventi-svizzera.sql). Si può rieseguire. Annulla con black-market-neuron-down.sql
-- =====================================================================================
begin;

-- ---------- 1. Card Game ID ----------
create table if not exists public.neuron_profiles (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  cgid text check (cgid is null or cgid ~ '^[0-9]{6,16}$'),
  cgid_public boolean not null default false,
  updated_at timestamptz not null default now()
);
alter table public.neuron_profiles enable row level security;
revoke all on public.neuron_profiles from public, anon, authenticated;

-- chi può vedere il Card Game ID di p_user
create or replace function public._neuron_can_see(p_viewer uuid, p_user uuid) returns boolean language sql stable security definer set search_path = public as $$
  select p_viewer = p_user
      or exists (select 1 from public.profiles p where p.id = p_viewer and not p.suspended and p.role in ('organizer','moderator','admin'))
      or exists (select 1 from public.neuron_profiles n where n.user_id = p_user and n.cgid_public) $$;

create or replace function public.neuron_profile_get(p_user uuid default null) returns jsonb language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['user','organizer','moderator','admin']::public.app_role[]); u uuid := coalesce(p_user, v); n public.neuron_profiles%rowtype;
begin
  select * into n from public.neuron_profiles where user_id = u;
  return jsonb_build_object('user_id', u, 'mine', u = v,
    'cgid', case when public._neuron_can_see(v, u) then n.cgid end,
    'cgid_public', coalesce(n.cgid_public, false), 'has_cgid', n.cgid is not null);
end $$;

create or replace function public.neuron_profile_set(p_cgid text, p_public boolean default false) returns jsonb language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['user','organizer','moderator','admin']::public.app_role[]); c text := nullif(regexp_replace(coalesce(p_cgid, ''), '[^0-9]', '', 'g'), '');
begin
  if coalesce(p_cgid, '') ~ '[^0-9 .\-]' or (c is not null and c !~ '^[0-9]{6,16}$') then raise exception 'Il Card Game ID è fatto di sole cifre (lo trovi in NEURON, nella schermata del tuo ID)'; end if;
  insert into public.neuron_profiles (user_id, cgid, cgid_public, updated_at) values (v, c, coalesce(p_public, false), now())
    on conflict (user_id) do update set cgid = excluded.cgid, cgid_public = excluded.cgid_public, updated_at = now();
  return public.neuron_profile_get(v);
end $$;

-- ---------- 2. Eventi OTS con abbinamenti da NEURON ----------
alter table public.events
  add column if not exists pairing_source text not null default 'system' check (pairing_source in ('system','neuron')),
  add column if not exists neuron_code text check (neuron_code is null or char_length(neuron_code) <= 60);

create or replace function public.neuron_event_set(p_event uuid, p_on boolean, p_code text default null) returns jsonb language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['organizer','admin']::public.app_role[]); e public.events%rowtype;
begin
  if not public._can_manage_event(p_event, v) then raise exception 'Non sei l''organizzatore di questo evento'; end if;
  select * into e from public.events where id = p_event for update;
  if e.event_format <> 'swiss' then raise exception 'Gli abbinamenti da NEURON valgono solo per i tornei svizzeri con lobby'; end if;
  if e.event_status <> 'open' and coalesce(p_on, false) <> (e.pairing_source = 'neuron') then
    raise exception 'Gli abbinamenti da NEURON si attivano o tolgono solo finché le iscrizioni sono aperte'; end if;
  update public.events set pairing_source = case when coalesce(p_on, false) then 'neuron' else 'system' end,
         neuron_code = nullif(btrim(coalesce(p_code, '')), '') where id = p_event;
  perform public._audit(v, 'neuron_event_set', 'event', p_event::text, null, jsonb_build_object('on', coalesce(p_on, false), 'code', p_code), null);
  return jsonb_build_object('ok', true);
end $$;

-- il generatore di turni originale resta com'è (rinominato); con NEURON il turno si apre senza accoppiamenti
do $$ begin
  if not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = '_swiss_make_round_system') then
    alter function public._swiss_make_round(uuid, integer, uuid) rename to _swiss_make_round_system;
  end if;
end $$;
create or replace function public._swiss_make_round(p_event uuid, p_round integer, p_by uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if (select pairing_source from public.events where id = p_event) = 'neuron' then
    return jsonb_build_object('pairs', 0, 'bye', null, 'rematches', 0, 'neuron', true);
  end if;
  return public._swiss_make_round_system(p_event, p_round, p_by);
end $$;

-- un giocatore indica chi affronta in questo turno (letto su NEURON): nasce il match, da confermare con il risultato
create or replace function public.neuron_pair(p_event uuid, p_opponent uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['user','organizer','moderator','admin']::public.app_role[]); e public.events%rowtype; m_id uuid := gen_random_uuid();
begin
  select * into e from public.events where id = p_event for update;
  if not found or e.event_format <> 'swiss' or e.pairing_source <> 'neuron' then raise exception 'Questo evento non usa gli abbinamenti da NEURON'; end if;
  if e.event_status <> 'running' then raise exception 'Il torneo non è in corso'; end if;
  if p_opponent is null or p_opponent = v then raise exception 'Scegli il tuo avversario'; end if;
  if (select count(*) from public.event_participants where event_id = p_event and user_id in (v, p_opponent) and not dropped) <> 2 then
    raise exception 'Tu e il tuo avversario dovete essere iscritti al torneo (e non ritirati)'; end if;
  if exists (select 1 from public.matches where event_id = p_event and round = e.current_round and (player_a in (v, p_opponent) or player_b in (v, p_opponent))) then
    raise exception 'Uno di voi ha già un match nel turno %', e.current_round; end if;
  if exists (select 1 from public.event_byes where event_id = p_event and round = e.current_round and user_id in (v, p_opponent)) then
    raise exception 'Uno di voi riposa in questo turno'; end if;
  perform set_config('tempio.swiss_internal', '1', true);
  insert into public.matches (id, event_id, round, player_a, player_b, created_by) values (m_id, p_event, e.current_round, v, p_opponent, v);
  perform set_config('tempio.swiss_internal', '', true);
  perform public._audit(v, 'neuron_pair', 'match', m_id::text, null, jsonb_build_object('event', p_event, 'round', e.current_round, 'opponent', p_opponent), null);
  return jsonb_build_object('match', m_id, 'round', e.current_round);
end $$;

-- abbinamento sbagliato: lo toglie uno dei due giocatori (finché nessun risultato è stato indicato) o l'organizzatore
create or replace function public.neuron_unpair(p_match uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['user','organizer','moderator','admin']::public.app_role[]); m public.matches%rowtype; e public.events%rowtype; org boolean;
begin
  select * into m from public.matches where id = p_match for update;
  if not found then raise exception 'Match inesistente'; end if;
  select * into e from public.events where id = m.event_id;
  if e.pairing_source <> 'neuron' or e.event_status <> 'running' then raise exception 'Questo match non si può togliere'; end if;
  if m.status <> 'pending' then raise exception 'Il risultato è già registrato'; end if;
  org := public._can_manage_event(m.event_id, v);
  if not org and v not in (m.player_a, m.player_b) then raise exception 'Non giochi questo match'; end if;
  if not org and exists (select 1 from public.event_match_reports where match_id = p_match) then
    raise exception 'C''è già un risultato indicato: chiedi all''organizzatore'; end if;
  delete from public.matches where id = p_match;
  perform public._audit(v, 'neuron_unpair', 'match', p_match::text, null, jsonb_build_object('event', m.event_id), null);
  return jsonb_build_object('ok', true);
end $$;

-- informazioni NEURON di un evento: modalità, codice, avversari possibili nel turno, Card Game ID (per l'organizzatore)
create or replace function public.neuron_event_info(p_event uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['user','organizer','moderator','admin']::public.app_role[]); e public.events%rowtype; org boolean; busy uuid[];
begin
  select * into e from public.events where id = p_event;
  if not found then raise exception 'Evento inesistente'; end if;
  org := public._can_manage_event(p_event, v);
  select coalesce(array_agg(u), '{}') into busy from (
    select player_a u from public.matches where event_id = p_event and round = e.current_round
    union select player_b from public.matches where event_id = p_event and round = e.current_round
    union select user_id from public.event_byes where event_id = p_event and round = e.current_round) x;
  return jsonb_build_object('neuron', e.pairing_source = 'neuron', 'code', e.neuron_code, 'format', e.event_format, 'status', e.event_status,
    'round', e.current_round, 'is_organizer', org,
    'me_free', e.event_status = 'running' and exists (select 1 from public.event_participants where event_id = p_event and user_id = v and not dropped) and not (v = any(busy)),
    'candidates', coalesce((select jsonb_agg(jsonb_build_object('user_id', p.id, 'nickname', p.nickname) order by lower(p.nickname))
                            from public.event_participants ep join public.profiles p on p.id = ep.user_id
                           where ep.event_id = p_event and not ep.dropped and ep.user_id <> v and not (ep.user_id = any(busy))), '[]'::jsonb),
    'cgids', case when org then coalesce((select jsonb_agg(jsonb_build_object('user_id', p.id, 'nickname', p.nickname, 'cgid', n.cgid) order by lower(p.nickname))
                            from public.event_participants ep join public.profiles p on p.id = ep.user_id left join public.neuron_profiles n on n.user_id = ep.user_id
                           where ep.event_id = p_event and not ep.dropped), '[]'::jsonb) end);
end $$;

-- eventi NEURON in arrivo o in corso (per la pagina NEURON)
create or replace function public.neuron_events() returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'name', e.name, 'date', e.event_date, 'status', e.event_status, 'code', e.neuron_code,
           'round', e.current_round, 'rounds', e.rounds_planned,
           'players', (select count(*) from public.event_participants ep where ep.event_id = e.id and not ep.dropped),
           'joined', exists (select 1 from public.event_participants ep where ep.event_id = e.id and ep.user_id = auth.uid() and not ep.dropped))
           order by e.event_date, e.created_at), '[]'::jsonb)
    from public.events e where e.pairing_source = 'neuron' and e.event_status in ('open','running') $$;

-- ---------- 3. Deck ----------
create table if not exists public.user_decks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  name text not null check (char_length(name) between 1 and 60),
  main integer[] not null default '{}' check (coalesce(array_length(main, 1), 0) <= 60),
  extra integer[] not null default '{}' check (coalesce(array_length(extra, 1), 0) <= 15),
  side integer[] not null default '{}' check (coalesce(array_length(side, 1), 0) <= 15),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists user_decks_user_idx on public.user_decks (user_id, updated_at desc);
alter table public.user_decks enable row level security;
revoke all on public.user_decks from public, anon, authenticated;

create or replace function public.deck_list() returns jsonb language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['user','organizer','moderator','admin']::public.app_role[]);
begin
  return coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'name', d.name, 'main', d.main, 'extra', d.extra, 'side', d.side, 'updated_at', d.updated_at) order by d.updated_at desc)
                     from public.user_decks d where d.user_id = v), '[]'::jsonb);
end $$;

create or replace function public.deck_save(p_id uuid, p_name text, p_main integer[], p_extra integer[], p_side integer[]) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['user','organizer','moderator','admin']::public.app_role[]); d uuid; nm text := btrim(coalesce(p_name, ''));
begin
  if nm = '' or char_length(nm) > 60 then raise exception 'Dai al deck un nome (massimo 60 caratteri)'; end if;
  if coalesce(array_length(p_main, 1), 0) > 60 or coalesce(array_length(p_extra, 1), 0) > 15 or coalesce(array_length(p_side, 1), 0) > 15 then
    raise exception 'Un deck ha al massimo 60 carte nel Main Deck e 15 nell''Extra e nel Side'; end if;
  if exists (select 1 from unnest(coalesce(p_main, '{}') || coalesce(p_extra, '{}') || coalesce(p_side, '{}')) x where x is null or x <= 0) then
    raise exception 'Codici delle carte non validi'; end if;
  if p_id is null then
    if (select count(*) from public.user_decks where user_id = v) >= 30 then raise exception 'Puoi salvare al massimo 30 deck: eliminane uno'; end if;
    insert into public.user_decks (user_id, name, main, extra, side) values (v, nm, coalesce(p_main, '{}'), coalesce(p_extra, '{}'), coalesce(p_side, '{}')) returning id into d;
  else
    update public.user_decks set name = nm, main = coalesce(p_main, '{}'), extra = coalesce(p_extra, '{}'), side = coalesce(p_side, '{}'), updated_at = now()
      where id = p_id and user_id = v returning id into d;
    if d is null then raise exception 'Deck inesistente'; end if;
  end if;
  return d;
end $$;

create or replace function public.deck_delete(p_id uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['user','organizer','moderator','admin']::public.app_role[]);
begin
  delete from public.user_decks where id = p_id and user_id = v;
  if not found then raise exception 'Deck inesistente'; end if;
  return jsonb_build_object('ok', true);
end $$;

-- ---------- permessi ----------
revoke all on function public._neuron_can_see(uuid, uuid), public._swiss_make_round(uuid, integer, uuid), public._swiss_make_round_system(uuid, integer, uuid)
  from public, anon, authenticated;
revoke all on function public.neuron_profile_get(uuid), public.neuron_profile_set(text, boolean), public.neuron_event_set(uuid, boolean, text),
  public.neuron_pair(uuid, uuid), public.neuron_unpair(uuid), public.neuron_event_info(uuid), public.neuron_events(),
  public.deck_list(), public.deck_save(uuid, text, integer[], integer[], integer[]), public.deck_delete(uuid) from public, anon;
grant execute on function public.neuron_profile_get(uuid), public.neuron_profile_set(text, boolean), public.neuron_event_set(uuid, boolean, text),
  public.neuron_pair(uuid, uuid), public.neuron_unpair(uuid), public.neuron_event_info(uuid), public.neuron_events(),
  public.deck_list(), public.deck_save(uuid, text, integer[], integer[], integer[]), public.deck_delete(uuid) to authenticated;

commit;
