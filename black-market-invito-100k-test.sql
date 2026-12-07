-- =====================================================================
-- TEST MIGRAZIONE 064 (solo su un progetto di prova; finisce con rollback).
-- Eseguire dopo black-market-invito-100k.sql.
-- =====================================================================
begin;
do $$ begin
  if public._setting('invite_bonus_bc') <> 100000 then raise exception 'T1 KO: bonus %', public._setting('invite_bonus_bc'); end if;
  raise notice 'T1 OK: bonus invito 100000';
end $$;
rollback;
