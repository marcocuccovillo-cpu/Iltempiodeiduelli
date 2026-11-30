-- =====================================================================================
--  IL TEMPIO DEI DUELLI — Migrazione 056: l'app semplice (solo Ladder, Elo e scommesse)
--  La nuova app (index.html) mostra solo sfide, classifica Elo e scommesse; taglie, Eroi e il resto non compaiono più
--  (i dati restano nel database). Le quote delle scommesse finora tenevano conto anche delle taglie sui giocatori:
--  con le taglie nascoste quel segnale non si vede e non si capisce, quindi si spegne. Restano i risultati in Ladder e le puntate.
--    bet_w_bounty   30 → 0
--  Solo un'impostazione: nessuna funzione e nessun dato cambiano. Le scommesse già piazzate restano con la loro quota.
--  Si può rieseguire. Annulla con black-market-app-semplice-down.sql
-- =====================================================================================
begin;
update public.system_settings set value_int = 0 where key = 'bet_w_bounty';
commit;
