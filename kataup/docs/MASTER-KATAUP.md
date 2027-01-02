# MASTER — KataUp (applicazione a sé)

Stato al **2 gennaio 2027**. Nata dalla pagina dei Rituali a corpo libero del portale KataClimb.
Il documento dell'applicazione dentro il portale resta `kataclimb/docs/MASTER-RITUALI.md`: lì stanno esercizi, figure, voce, lingue, regole. Qui sta solo quello che riguarda l'applicazione staccata.

## 1. Decisioni di Marco (2 gen 2027)
- Nome: **KataUp**, uguale in tutte le lingue. Sotto il nome, una riga tradotta che dice cosa fa.
- Prezzo: 20 € l'anno, senza mese di prova.
- Si vende dal sito, non dagli store. Pagamento con Stripe, incassa Syncrolink.
- Indirizzo: un dominio suo (kataup, da comprare su Cloudflare). Intanto un indirizzo provvisorio di Cloudflare Pages.
- L'applicazione nel portale (kataclimb.com) resta com'è: questa parte come copia.
- Icona: resta la K con l'omino. L'aquila che vola, con azzurro e sole, è per la schermata che accoglie e per le notifiche.
- Notifiche: vanno fatte qui, non sul portale (il permesso è legato all'indirizzo), e dopo che c'è l'indirizzo definitivo. Sono frasi di presenza, non promemoria: riportano la persona a sé, non dicono "fai la seduta".
- Per l'app dello store, più avanti: suono di notifica proprio (campana tibetana) e riquadro sulla Home.
- Sfondo più chiaro e allegro al posto del nero: idea aperta, non decisa.

## 2. Cosa c'è in questa cartella
| File | Cosa fa |
|---|---|
| `index.html` | L'applicazione. Generata da `kataclimb/mobilita-bacino-anche.html`. |
| `rituali-es.js` | Dizionario spagnolo: quello del portale più le frasi cambiate qui. |
| `manifest.webmanifest`, `icon-*.png`, `favicon.ico` | Nome e icona sulla Home. |
| `strumenti/da-portale.py` | Rigenera tutto dalla pagina del portale. |

## 3. Cosa cambia rispetto alla pagina del portale
- Nome KataUp nel titolo, nella schermata di accesso, in alto e sull'icona.
- Via "Torna al portale". Via il riquadro "mettila sulla Home" quando è aperta dalla sua icona.
- Accesso: "Entra con la tua email e la tua password"; per la password dimenticata rimanda a `kataclimb.com/imposta-password.html`.
- Tolta la parola "portale" da diario, foto e "Dì la tua".
- Tutto il resto è identico: stessi esercizi, stessa voce, stesse lingue (prova in browser: voce uguale frase per frase a quella del portale).

## 4. Come si aggiorna
La sorgente è la pagina del portale. Dopo una modifica ai Rituali su kataclimb:
```
python3 kataup/strumenti/da-portale.py <repo kataclimb> <cartella kataup>
```
Se la pagina del portale è cambiata in uno dei punti che lo script tocca, lo script si ferma e dice quale.

## 5. Cosa NON è ancora staccato
- **Account e dati:** usa lo stesso database del portale (Supabase `wbtougychlhnlcnonqge`): stessi account, stesso diario. Chi ha un account KataClimb entra con quello. Non c'è ancora iscrizione propria.
- **Pagamento:** non c'è. Nessun controllo dell'abbonamento: oggi entra chiunque abbia un account e sia ammesso dalle regole del portale.
- **Parti:** superiore ed equilibrio restano visibili solo al creator, come nel portale.
- **Testo "È una prova"** nella scheda Info: parla ancora del portale e del regalo di Natale. Va riscritto da Marco per KataUp.
- **Mail della password e pagina d'invito:** sono quelle del portale, in italiano.
- **Uso senza rete, tasto "Installa", notifiche:** da fare.

## 6. Passi per metterla online
1. Creare su GitHub il repo vuoto `kataup` (da fare da Marco: da chat non si può).
2. Claude ci porta dentro questa cartella.
3. Su Cloudflare: Workers e Pages → Crea → Pages → Collega a Git → repo `kataup`. Nessun comando di build, cartella di uscita `/`. Dà un indirizzo `kataup.pages.dev` (o simile).
4. Comprare il dominio su Cloudflare (Registrazione domini) e attaccarlo al progetto (Domini personalizzati).
5. Verifica: accesso, una seduta, diario, spagnolo.

## 7. Verifica del 2 gen 2027 (browser di prova, database finto)
- Italiano: voce identica a quella del portale (1.768 frasi). A schermo cambiano solo i testi elencati al §3.
- Spagnolo: 0 frasi rimaste in italiano a schermo, 0 nella voce.
- Accesso senza sessione: compare la richiesta di email e password, dopo l'accesso si apre l'applicazione.
- Non provata online né su un telefono: non ha ancora un indirizzo.
