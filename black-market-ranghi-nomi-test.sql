-- =====================================================================
-- TEST MIGRAZIONE 065 (solo su un progetto di prova; finisce con rollback).
-- Eseguire dopo black-market-ranghi-nomi.sql.
-- =====================================================================
begin;
do $$ declare n text := ''; i int; begin
  for i in 1..6 loop n := n || public.ladder_rank_name(i) || ','; end loop;
  if n <> 'Sentinella,Paladino,Templare,Sovrano,Titano,Vertex,' then raise exception 'T1 KO: %', n; end if;
  if public.ladder_rank_name(0) <> 'Sentinella' or public.ladder_rank_name(9) <> 'Vertex' then raise exception 'T2 KO: limiti'; end if;
  raise notice 'T1-T2 OK: %', n;
end $$;
rollback;
