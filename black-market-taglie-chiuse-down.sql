-- Annulla la migrazione 057: si possono di nuovo mettere taglie. I rimborsi già fatti restano (le taglie annullate non si riaprono).
begin;
drop trigger if exists bounties_closed_guard on public.bounties;
drop function if exists public._bounties_closed_guard();
drop function if exists public._bounties_close_all();
delete from public.system_settings where key = 'bounties_enabled';
commit;
