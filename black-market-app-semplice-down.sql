-- Annulla la migrazione 056: le taglie tornano a pesare nelle quote delle scommesse (valore di partenza 30%).
begin;
update public.system_settings set value_int = 30 where key = 'bet_w_bounty';
commit;
