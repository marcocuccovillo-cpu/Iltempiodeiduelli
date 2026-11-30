-- Annulla la migrazione 055 (companion NEURON). Rimette il generatore di turni dei tornei svizzeri com'era.
-- ATTENZIONE: cancella i Card Game ID e i deck salvati. Gli eventi con abbinamenti da NEURON tornano tornei svizzeri normali
-- (i match già registrati restano; dai turni successivi gli accoppiamenti li genera di nuovo il sistema).
begin;
drop function if exists public.neuron_profile_get(uuid);
drop function if exists public.neuron_profile_set(text, boolean);
drop function if exists public.neuron_event_set(uuid, boolean, text);
drop function if exists public.neuron_pair(uuid, uuid);
drop function if exists public.neuron_unpair(uuid);
drop function if exists public.neuron_event_info(uuid);
drop function if exists public.neuron_events();
drop function if exists public._neuron_can_see(uuid, uuid);
drop function if exists public.deck_list();
drop function if exists public.deck_save(uuid, text, integer[], integer[], integer[]);
drop function if exists public.deck_delete(uuid);
do $$ begin
  if exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = '_swiss_make_round_system') then
    drop function if exists public._swiss_make_round(uuid, integer, uuid);
    alter function public._swiss_make_round_system(uuid, integer, uuid) rename to _swiss_make_round;
  end if;
end $$;
revoke all on function public._swiss_make_round(uuid, integer, uuid) from public, anon, authenticated;
alter table public.events drop column if exists pairing_source, drop column if exists neuron_code;
drop table if exists public.user_decks;
drop table if exists public.neuron_profiles;
commit;
