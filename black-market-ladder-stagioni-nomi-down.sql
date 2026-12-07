-- =====================================================================
-- ANNULLA LA MIGRAZIONE 067 (nomi delle stagioni). Si può rieseguire.
-- Toglie i nomi; l'inizio della stagione (066) resta. Torna admin_ladder_new_season(motivazione) della 066.
-- =====================================================================
begin;
drop function if exists public.admin_ladder_season_rename(text, text);
drop function if exists public.admin_ladder_new_season(text, text);
drop function if exists public._season_name(text);
drop table if exists public.ladder_seasons;
create or replace function public.admin_ladder_new_season(p_reason text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['admin']::public.app_role[]); r jsonb;
begin
  if p_reason is null or char_length(btrim(p_reason)) < 5 then raise exception 'Motivazione obbligatoria'; end if;
  r := public._ladder_new_season();
  perform public._audit(v, 'ladder_new_season', 'ladder', null, null, r, btrim(p_reason));
  return r;
end $$;
revoke all on function public.admin_ladder_new_season(text) from public, anon;
grant execute on function public.admin_ladder_new_season(text) to authenticated;
commit;
