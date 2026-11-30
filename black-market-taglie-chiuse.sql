-- =====================================================================================
--  IL TEMPIO DEI DUELLI — Migrazione 057: chiusura delle taglie
--  Le taglie non fanno più parte dell'app. Questa migrazione:
--   1. ANNULLA tutte le taglie ancora aperte («attive» o «in revisione») e RESTITUISCE i BC a chi le aveva messe, ognuno con il suo
--      movimento nel registro («Quota restituita», stessa scrittura di un annullamento dell'amministratore: mai due volte la stessa taglia).
--   2. BLOCCA la creazione di nuove taglie (anche dal vecchio Black Market o chiamando il database direttamente), finché l'impostazione
--      bounties_enabled non torna a 1.
--  Non tocca le taglie già riscosse o già annullate, né Ladder, Elo e scommesse. Si può rieseguire (le taglie già rimborsate non vengono ripagate).
--  Annullamento: black-market-taglie-chiuse-down.sql (riapre la CREAZIONE di taglie; i rimborsi già fatti restano).
--  Da eseguire DOPO la 056.
-- =====================================================================================
begin;

insert into public.system_settings (key, value_int, description) values
 ('bounties_enabled', 0, 'Taglie: 1 = si possono mettere taglie, 0 = chiuse (migrazione 057)')
on conflict (key) do update set value_int = 0;

-- 1. rimborso delle taglie aperte (funzione interna: la usa anche il test)
create or replace function public._bounties_close_all() returns jsonb language plpgsql security definer set search_path = public as $$
declare b public.bounties%rowtype; n integer := 0; tot bigint := 0;
begin
  for b in select * from public.bounties where status in ('active','under_review') order by created_at for update loop
    update public.bounties set status = 'cancelled', settled_at = clock_timestamp() where id = b.id;
    perform public._ledger_move(b.creator_id, b.amount, 'bounty_refund', 'bounty', b.id, 'cancel:' || b.id, 'Taglia chiusa: quota restituita');
    perform public._audit(null, 'cancel_bounty', 'bounty', b.id::text, to_jsonb(b), jsonb_build_object('status', 'cancelled'), 'Chiusura delle taglie (migrazione 057)');
    n := n + 1; tot := tot + b.amount;
  end loop;
  return jsonb_build_object('cancelled', n, 'refunded_bc', tot);
end $$;
revoke all on function public._bounties_close_all() from public, anon, authenticated;
select public._bounties_close_all() as taglie_chiuse;

-- 2. niente taglie nuove
create or replace function public._bounties_closed_guard() returns trigger language plpgsql set search_path = public as $$
begin
  if coalesce(public._setting('bounties_enabled'), 0) <> 1 then raise exception 'Le taglie non sono più disponibili'; end if;
  return new;
end $$;
drop trigger if exists bounties_closed_guard on public.bounties;
create trigger bounties_closed_guard before insert on public.bounties for each row execute function public._bounties_closed_guard();
revoke all on function public._bounties_closed_guard() from public, anon, authenticated;
-- l'ordine conta: il blocco va messo DOPO il rimborso (il rimborso non crea taglie, quindi non lo tocca comunque)

commit;
