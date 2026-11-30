# Ladder del Tempio (Il Tempio Dei Duelli)
App (PWA) della community Yu-Gi-Oh! di Bologna: Ladder (sfide e classifica Elo) e scommesse in BC sulle sfide, più gli strumenti per il tavolo e le FAQ.
Sito statico su GitHub Pages (tutti i file nella cartella principale); dati e regole su Supabase.
L'app è `index.html`: un file solo (stile e codice dentro), con quattro schede: Classifica, Sfide, Scommesse, Profilo. Usa le funzioni del database già esistenti (`ladder_*`, `bet_*`).
Strumenti: `duel-simulator.html`, `gestisci-torneo.html`, `match-pro.html`, `deck-analyzer.html`, più `faq.html`; usano la navigazione comune di `tempio.js` + `tempio.css`. Cache offline in `sw.js`.
`black-market.html` resta come pannello completo per gli amministratori (impostazioni, utenti, correzioni). `eroi.html`, `sentiero.html` e il resto del vecchio Black Market non sono più collegati all'app: i loro dati restano nel database.
Database: i file `*.sql` si eseguono nell'SQL Editor di Supabase, nell'ordine indicato nell'intestazione di ognuno; si possono rieseguire.
Ogni migrazione ha `-test.sql` (solo su un progetto di prova vuoto, finisce con rollback) e `-down.sql` (annullamento).
Tutti i BC passano dal registro contabile; interruttori e valori del gioco in Black Market › Admin › Impostazioni.
Le regole spiegate agli utenti stanno solo in `faq.html`: aggiornala quando cambia un gioco.
Dopo ogni modifica alzare il numero `?v=` dei file cambiati e `CACHE` in `sw.js`, così i telefoni scaricano la versione nuova.
Grafica: palette «Notte Arcana» (indaco #0c0a1d, viola #8b6bff, magenta #ff4fa3, oro #f5b942 per primo posto e BC); logo `ladder-logo.svg`, da cui sono generate le icone PNG e `og-tempio.jpg`.

## App Android (APK)
`android/` è una Trusted Web Activity: l'app «Ladder» apre `https://marcocuccovillo-cpu.github.io/Iltempiodeiduelli/index.html` dentro Chrome a schermo intero; le notifiche push del sito arrivano come notifiche dell'app e l'app si aggiorna da sola quando si pubblica il sito.
- Si costruisce su GitHub: Actions › **APK Android** › Run workflow (parte anche da solo quando cambia `android/`). Il file `.apk` si scarica dal riepilogo dell'esecuzione (Artifacts) e, sul ramo `main` con la chiave configurata, dalla pagina **Releases**.
- Chiave di firma: quattro secrets del repository (Settings › Secrets and variables › Actions): `KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_ALIAS`, `KEY_PASSWORD`. Senza, esce un APK «-prova» con chiave temporanea, che non si può aggiornare. Conservare la chiave: senza non si pubblicano più aggiornamenti.
- Barra dell'indirizzo: per nasconderla Android deve verificare il dominio. Il file `android/assetlinks.json` va pubblicato in `https://marcocuccovillo-cpu.github.io/.well-known/assetlinks.json`, cioè nel repository `marcocuccovillo-cpu.github.io` (cartella `.well-known`, con un file `.nojekyll` nella radice). Finché manca, l'app funziona ma mostra in alto una barra con l'indirizzo.
