-- =====================================================================
-- MIGRAZIONE 065: nuovi nomi dei ranghi. Si può rieseguire.
-- Eseguire dopo black-market-ladder-ranghi.sql (063).
-- Da I a VI: Sentinella, Paladino, Templare, Sovrano, Titano, Vertex.
-- Cambia solo il nome: gradi, punti e storico restano come sono.
-- Classifica, notifiche e messaggi nuovi usano subito i nomi nuovi; le notifiche già inviate restano col testo di allora.
-- =====================================================================
begin;
create or replace function public.ladder_rank_name(p_tier integer) returns text language sql immutable as $$
  select (array['Sentinella','Paladino','Templare','Sovrano','Titano','Vertex'])[greatest(1, least(6, p_tier))] $$;
grant execute on function public.ladder_rank_name(integer) to authenticated;
commit;
