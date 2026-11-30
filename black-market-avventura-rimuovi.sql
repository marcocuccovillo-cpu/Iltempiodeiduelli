-- =====================================================================
-- MIGRAZIONE 062 — Rimuove l'Avventura (migrazioni 059, 060 e 061). Si può rieseguire.
-- ATTENZIONE: CANCELLA per sempre eroi, missioni, oggetti, alleati e battaglie dell'Avventura.
-- Restano: i BC già guadagnati (portafogli e registro, il tipo di movimento adv_reward resta ammesso)
-- e l'archivio della vecchia Guerra degli Eroi (tabelle game_*), che non viene toccato.
-- =====================================================================
begin;
drop function if exists public.adv_state();
drop function if exists public.adv_set_look(jsonb);
drop function if exists public.adv_set_title(text);
drop function if exists public.adv_save_pos(text, numeric, numeric);
drop function if exists public.adv_equip(text);
drop function if exists public.adv_set_ally(text);
drop function if exists public.adv_event(text, text);
drop function if exists public.adv_travel(text);
drop function if exists public.adv_battle_start(text);
drop function if exists public.adv_battle_act(uuid, text);
drop function if exists public._adv_create(uuid);
drop function if exists public._adv_gain(uuid, integer, integer, boolean, text, uuid);
drop function if exists public._adv_stats(uuid);
drop function if exists public._adv_set(uuid, text, integer);
drop function if exists public._adv_get(uuid, text);
drop function if exists public._adv_need(integer);
drop function if exists public._adv_foe(text, uuid);
drop function if exists public._adv_foe(text);
drop table if exists public.adv_bc_days, public.adv_battles, public.adv_titles, public.adv_looks, public.adv_allies, public.adv_inventory, public.adv_items, public.adv_progress, public.adv_heroes;
drop function if exists public._adv_ally_look();
delete from public.system_settings where key in ('adv_enabled', 'adv_bc_day');
commit;
