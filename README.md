# VERTEX Duel League (by Il Tempio Dei Duelli)
App (PWA) della community Yu-Gi-Oh! di Bologna: Ladder a ranghi (sfide, abbinamento automatico, inviti su WhatsApp) e scommesse in BC sulle sfide, più le FAQ.
Sito statico su GitHub Pages (tutti i file nella cartella principale); dati e regole su Supabase.
L'app è `index.html` (codice dentro, grafica in `vertex.css`, condivisa con `admin.html`), con quattro schede: Classifica, Sfide, Scommesse, Profilo. Usa le funzioni del database già esistenti (`ladder_*`, `bet_*`).
Ranghi (`black-market-ladder-ranghi.sql`): 6 ranghi per formato (Sentinella, Paladino, Templare, Sovrano, Titano, Vertex; nomi in `ladder_rank_name`, migrazione 065) in `ladder_ranks`, storico in `ladder_rank_log`; ogni 3 vittorie si sblocca la sfida di promozione (`ladder_promo_challenge`) contro uno dello stesso rango; a zero punti 3 sconfitte di fila fanno scendere. `ladder_find` abbina l'avversario più simile (rango, Elo nascosto, attività). I ranghi si applicano con trigger alla chiusura del match e si annullano se un admin annulla il match; l'Elo resta calcolato ma non si mostra più. Valori in Impostazioni: `ladder_rank_wins`, `ladder_rank_demote`, `ladder_rank_gap`.
`faq.html` usa la navigazione comune di `tempio.js` + `tempio.css`. Gli strumenti per il tavolo (Duel Simulator, Gestisci torneo, Match Pro, Deck Analyzer) sono stati tolti. Cache offline in `sw.js`.
`admin.html` è il pannello amministratore (sfide contestate e correzioni, utenti, regole di Ladder/ranghi/scommesse/inviti, registro): mostra solo le impostazioni ancora in uso. `black-market.html` ora rimanda all'app (o al pannello con `#/admin`). Il vecchio Black Market (eroi, Sentiero, shop, taglie, fazioni…) è stato eliminato dal sito: restano solo i suoi dati e le sue funzioni nel database.
Database: i file `*.sql` si eseguono nell'SQL Editor di Supabase, nell'ordine indicato nell'intestazione di ognuno; si possono rieseguire.
Ogni migrazione ha `-test.sql` (solo su un progetto di prova vuoto, finisce con rollback) e `-down.sql` (annullamento).
Tutti i BC passano dal registro contabile; interruttori e valori del gioco in Black Market › Admin › Impostazioni.
Le regole spiegate agli utenti stanno solo in `faq.html`: aggiornala quando cambia un gioco.
Dopo ogni modifica alzare il numero `?v=` dei file cambiati e `CACHE` in `sw.js`, così i telefoni scaricano la versione nuova.
Grafica dell'app: stile «Neon Grid» (nero #04050c con griglia, ciano #3ef0ff, viola #8a6bff, magenta #ff3ea5; titoli Chakra Petch) con animazioni (griglia che scorre, scansione, glitch dei titoli, anelli). Logo `vertex-logo.svg`, da cui sono generate le icone PNG, `og-tempio.jpg` e le icone Android. Il grado del duellante è l'anello a 6 segmenti attorno alla foto, con il numero romano del rango.

## App Android (APK)
`android/` è una Trusted Web Activity: l'app «Ladder» apre `https://marcocuccovillo-cpu.github.io/Iltempiodeiduelli/index.html` dentro Chrome a schermo intero; le notifiche push del sito arrivano come notifiche dell'app e l'app si aggiorna da sola quando si pubblica il sito.
- Si costruisce su GitHub: Actions › **APK Android** › Run workflow (parte anche da solo quando cambia `android/`). Il file `.apk` si scarica dal riepilogo dell'esecuzione (Artifacts) e, sul ramo `main` con la chiave configurata, dalla pagina **Releases**.
- Chiave di firma: quattro secrets del repository (Settings › Secrets and variables › Actions): `KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_ALIAS`, `KEY_PASSWORD`. Senza, esce un APK «-prova» con chiave temporanea, che non si può aggiornare. Conservare la chiave: senza non si pubblicano più aggiornamenti.
- Barra dell'indirizzo: per nasconderla Android deve verificare il dominio. Il file `android/assetlinks.json` va pubblicato in `https://marcocuccovillo-cpu.github.io/.well-known/assetlinks.json`, cioè nel repository `marcocuccovillo-cpu.github.io` (cartella `.well-known`, con un file `.nojekyll` nella radice). Finché manca, l'app funziona ma mostra in alto una barra con l'indirizzo.

## Notifiche push
Catena: una riga nuova in `notifications` → **Database Webhook** → Edge Function **`send-push`** (file `send-push.ts`) → Web Push verso i dispositivi in `push_subscriptions`.
1. Chiavi VAPID: `npx web-push generate-vapid-keys`. La pubblica va nel database (Admin › chiave push, funzione `admin_set_push_key`), la privata solo nei secrets della funzione.
2. Edge Function: Supabase › Edge Functions › `send-push` (incolla `send-push.ts`, Deploy). Nelle impostazioni della funzione togli «Enforce JWT verification» (il controllo lo fa il segreto del webhook).
   Secrets (Edge Functions › Secrets): `VAPID_PUBLIC_KEY` (uguale a quella nel database), `VAPID_PRIVATE_KEY`, `VAPID_SUBJECT` (es. `mailto:…`), `PUSH_WEBHOOK_SECRET` (stringa lunga a caso).
3. Webhook: Supabase › Database › Webhooks › Create: tabella `notifications`, evento **Insert**, tipo Supabase Edge Functions › `send-push`, metodo POST, intestazione HTTP `x-webhook-secret` = lo stesso `PUSH_WEBHOOK_SECRET`.
4. Verifica: dall'app «Invia una prova», poi in SQL `select kind, created_at, pushed_at from notifications order by created_at desc limit 5;` — se `pushed_at` è pieno la push è partita. Errori: Edge Functions › send-push › Logs.
