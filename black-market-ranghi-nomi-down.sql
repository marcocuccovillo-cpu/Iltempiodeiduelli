-- =====================================================================
-- ANNULLA LA MIGRAZIONE 065: tornano i nomi Recluta … Leggenda. Si può rieseguire.
-- =====================================================================
begin;
create or replace function public.ladder_rank_name(p_tier integer) returns text language sql immutable as $$
  select (array['Recluta','Duellante','Veterano','Campione','Maestro','Leggenda'])[greatest(1, least(6, p_tier))] $$;
commit;
