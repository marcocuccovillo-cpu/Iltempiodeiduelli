-- =====================================================================
-- ANNULLA LA MIGRAZIONE 063 (Ladder a ranghi). Si può rieseguire.
-- Cancella ranghi e storico dei ranghi; match, Elo, premi e scommesse restano come sono.
-- =====================================================================
begin;
drop trigger if exists ladder_rank_on_insert on public.ladder_matches;
drop trigger if exists ladder_rank_on_close on public.ladder_matches;
drop function if exists public.ladder_find(text, boolean, text);
drop function if exists public.ladder_promo_challenge(uuid, text, text, text);
drop function if exists public.ladder_join(text);
drop function if exists public._trg_ladder_rank_insert();
drop function if exists public._trg_ladder_rank_close();
drop function if exists public._ladder_rank_apply(uuid, uuid, text, text, smallint, text);
drop view if exists public.ladder_rank_standings_v;
drop function if exists public.ladder_rank_name(integer);
drop table if exists public.ladder_rank_log, public.ladder_ranks;
alter table public.ladder_matches drop column if exists promo, drop column if exists matched;
delete from public.system_settings where key in ('ladder_rank_wins', 'ladder_rank_demote', 'ladder_rank_gap');
commit;
