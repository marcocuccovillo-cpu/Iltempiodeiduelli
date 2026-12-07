-- =====================================================================
-- MIGRAZIONE 064: bonus invito a 100.000 BC. Si può rieseguire.
-- Eseguire dopo black-market-inviti.sql (037) e black-market-ladder-ranghi.sql (063).
-- L'invitato riceve i BC al suo primo match concluso, come prima; cambia solo l'importo.
-- Si può modificare anche da Black Market › Admin › Impostazioni (invite_bonus_bc).
-- =====================================================================
begin;
update public.system_settings set value_int = 100000, updated_at = now()
 where key = 'invite_bonus_bc';
do $$ begin
  if not exists (select 1 from public.system_settings where key = 'invite_bonus_bc') then
    raise exception 'Manca invite_bonus_bc: esegui prima black-market-inviti.sql';
  end if;
end $$;
commit;
