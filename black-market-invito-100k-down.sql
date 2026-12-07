-- =====================================================================
-- ANNULLA LA MIGRAZIONE 064: bonus invito di nuovo a 100 BC. Si può rieseguire.
-- I bonus già pagati restano.
-- =====================================================================
begin;
update public.system_settings set value_int = 100, updated_at = now() where key = 'invite_bonus_bc';
commit;
