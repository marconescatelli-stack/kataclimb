# MASTER — Rituali a corpo libero

Documento di riferimento unico per l'applicazione "Rituali a corpo libero". Stato al **2 gennaio 2027**.
Si aggiorna a ogni modifica dell'app: cosa è cambiato, dove, cosa è online e cosa no. Qui non vanno nomi, mail o dati delle persone che la usano.

## 1. Cos'è

Pratica guidata a corpo libero dentro il portale KataClimb: una figura 3D mostra il movimento, una voce accompagna, un diario tiene traccia delle sedute. Nata come percorso per bacino e anche, poi estesa a collo-spalle-scapole e all'equilibrio.

- È un'applicazione **KataClimb** (il metodo). Non è un corso dell'Accademia RCC.
- Oggi è in **area di prova**: chi la usa è invitato, non paga, e sarà avvisato prima che diventi a pagamento. Nessun pagamento parte in automatico (decisione di Marco, 1 gen 2027).
- Lingue: italiano e spagnolo (interfaccia e tutte e tre le parti). Inglese più avanti. Vedi §11.

## 2. File

| File | Cosa fa |
|---|---|
| `mobilita-bacino-anche.html` | L'applicazione: figura, voce, sedute, diario. Richiede l'accesso. |
| `rituali-es.js` | Dizionario spagnolo: testo italiano della pagina → testo spagnolo, più le frasi composte con i numeri. Lo carica l'applicazione solo quando la lingua è "es". |
| `invito-rituali.html` | Pagina d'invito per chi non è nel portale: nome, cognome, mail → crea l'accesso. Senza login. |
| `profilo.html` | Riquadro "Rituali a corpo libero" nel Profilo (da lì si entra). |
| `entra.html`, `imposta-password.html` | Accesso e scelta della password (condivise con il portale). |
| `sql/mobilita/` | Registro delle migrazioni del database dell'app. |

Fuori dal repo: il servizio Cloudflare `kc-inserisci-contatto` (vedi §6).

## 3. Struttura della pratica

Tre parti. Ogni parte ha sedute in rotazione; ogni seduta ha 9 esercizi.

| Parte | Sedute | Chi la vede | Note |
|---|---|---|---|
| Inferiore (bacino e anche) | A, B, C | tutti | La parte originale. Si consiglia almeno 3 volte a settimana. |
| Superiore (collo, spalle, scapole) | A "sbloccare", B "tenute" | solo creator | In prova. |
| Equilibrio | in produzione una seduta sola; su dev A "stare", B "figure", C "angelo" | solo creator | Ultima parte, figure su una gamba. B più difficile di A, C più di B. |

Regola della rotazione: fatta la A si propone la B, poi la C, poi di nuovo la A. Conta l'ultima seduta salvata nel diario.

## 4. Principi (decisioni di Marco)

- **Guida, non parole generiche** (29 dic 2026): ogni indicazione dice direzione, verso, punto di riferimento esatto e cosa si deve sentire. Vale per testi, voce e figure. Regola completa in `CLAUDE.md`, sezione Regole UI.
- **Figure**: la parte che si muove è sempre evidenziata con frecce o cerchi rossi. Le mani si vedono sempre, aperte "a paletta", con il pollice.
- **Ritmo che calma**: mai mettere fretta. Se un esercizio dura troppo si tolgono ripetizioni, non si accelera. La voce non conta i secondi.
- **La spiegazione scritta non compare da sola**: si apre solo se la persona la tocca.
- **Bottone attivo blu.**
- **Equilibrio**: "si prova il difficile per trovare l'argine nel facile". Tallone al muro con la mano (A), con un dito (B), senza muro (C). Ginocchio d'appoggio morbido, ricordato dalla voce.
- **Chi ci si è messo va premiato**: anche una seduta parziale lascia traccia ("Ti ci sei messo: bravo"). Chi ha solo guardato non viene segnato (su dev, vedi §7).
- **Nessun assistente dentro l'app.**
- **Respiro (esercizio 1 della parte superiore)**: restano le mani sulle costole (l'asciugamano è stato scartato); si soffia dalla bocca; ritmo lento.

## 5. Database (Supabase, produzione)

| Tabella | Contenuto | Chiave | Chi legge | Chi scrive |
|---|---|---|---|---|
| `mobilita_sessioni` | Diario della parte inferiore: giorno, fatta, seduta A/B/C, sensazione (tre valori), nota | `user_id, giorno` | la persona, lo staff | la persona |
| `rituali_sedute` | Diario delle parti superiore ed equilibrio | `user_id, giorno, parte` | la persona, lo staff | la persona |
| `rituali_note_esercizio` | Nota per esercizio (com'è andata, secondi di tenuta, commento). Solo per l'Equilibrio. | `user_id, giorno, parte, seduta, esercizio, lato` | la persona, il creator | la persona |
| bucket `mobilita` | Foto del giorno zero, una cartella per persona | — | la persona | la persona |

- Nessuna di queste tabelle è aperta a chi non ha fatto l'accesso.
- `mobilita_sessioni` non è stata modificata per le parti nuove: si è aggiunta una tabella accanto, per non toccare le scritture già in uso.
- La pagina in produzione scrive solo su `mobilita_sessioni`. Le altre due tabelle esistono già ma le usa solo la versione su dev.

## 6. Accessi e invito

- La registrazione libera al portale è chiusa. Gli accessi li crea il servizio `kc-inserisci-contatto` (Cloudflare Worker), lo stesso che usa la segreteria con "Provisiona profilo".
- `invito-rituali.html` gli manda nome, cognome e mail. Il servizio crea la persona e l'account se mancano, e manda la mail per scegliere la password. Se la persona è già attiva sul portale non manda niente e la pagina dice "Hai già un accesso".
- Chi entra dall'invito è un normale `allievo` senza corsi: oggi non si distingue dagli altri iscritti.
- Il codice del servizio **non sta in questo repo**: sta su Cloudflare. Versione online: **v1.7**. Si controlla aprendo `/health` sull'indirizzo del servizio.

## 7. Cosa è online e cosa no (2 gen 2027)

**In produzione (kataclimb.com), dal 2 gen 2027 con il sì di Marco:**
- le tre parti, con superiore ed equilibrio visibili solo al creator;
- seduta segnata come fatta solo se almeno il 60% è stato eseguito davvero; stato "iniziata"; bottone "Non l'ho fatta, stavo solo guardando";
- equilibrio in tre sedute A/B/C con il muro disegnato;
- diario delle parti nuove e nota per esercizio dell'equilibrio;
- seduta B del bacino: cerchi sul fianco che cambiano verso a ogni giro; appoggio su una gamba con primo giro più corto (30 s, poi 60 s);
- spagnolo: scelta Italiano / Español in alto, interfaccia e tutte e tre le parti tradotte, voce spagnola (§11);
- niente ingrandimento della pagina col doppio tocco sulle frecce e sui tasti, né col pizzico sulla figura;
- salvataggio del diario che si riprova fino a tre volte, tiene da parte la lezione sul telefono se non passa e la salva alla riapertura; schermata finale che si chiude da sola;
- riga "Area di prova";
- pagina d'invito con la strada per chi ha già un accesso.

**Solo su dev:** niente.

**Come si pubblica:** dev e main hanno storie diverse e una richiesta diretta da dev a main va in conflitto. Si apre un ramo da main (`claude/prod-…`), ci si portano i file da dev, e si unisce quello in main.

## 8. Errori incontrati e rimedi

| Data | Cosa è successo | Causa | Rimedio |
|---|---|---|---|
| 29 dic 2026 | Figure sparite nelle sedute nuove (restava solo il piano con la freccia) | alle liste dei comandi nuove mancava la durata del ciclo | corretto, più una rete di sicurezza. **Le figure si verificano sempre dalla pagina vera**, non passando i valori a mano |
| 29 dic 2026 | Il telefono mostrava la pagina vecchia | le pagine restano in memoria 10 minuti | chiudere e riaprire; per forzare, aggiungere `?v=numero` all'indirizzo |
| 30 dic 2026 – 1 gen 2027 | A fine lezione "Non sono riuscito a segnarlo": la seduta non si salvava e la volta dopo veniva riproposta la stessa | dal telefono la scrittura non arrivava al database. Causa più probabile, non dimostrata: collegamento fermo per tutta la seduta, caduto al momento di scrivere | salvataggio che si riprova e lezione tenuta da parte (PR 403). Da confermare con l'uso |
| 1 gen 2027 | Invito: "Non sono riuscito a creare l'accesso" a chi aveva già un account | il servizio cercava l'account con un filtro per mail che Supabase ignora: vedeva solo i primi 50 account | servizio v1.7: la ricerca scorre tutto l'elenco. Nella pagina d'invito, strada "Password dimenticata?" (PR 405) |
| 2 gen 2027 | In spagnolo, nell'equilibrio, la voce parlava italiano | superiore ed equilibrio non erano ancora tradotti e la pagina era stata pubblicata lo stesso | tradotti; regola: una lingua non si pubblica a metà (§11) |
| 2 gen 2027 | Toccando più volte le frecce che girano la figura, l'iPhone ingrandiva la pagina | doppio tocco = ingrandimento del telefono | doppio tocco disattivato su frecce e tasti, pizzico disattivato sulla figura. Da confermare sul telefono |

## 9. Come si verifica

- Sintassi: estrarre gli script della pagina e passarli a `node --check`.
- Figure e tempi: aprire la pagina vera in un browser di prova, con il database finto, e guardare ogni esercizio di ogni seduta. Controllare che la voce non venga tagliata.
- Salvataggio: imitare il guasto (prima scrittura fallita, poi buona; rete assente e poi tornata).
- Dopo ogni pubblicazione: scaricare la pagina da kataclimb.com con `?v=numero` e cercare un segno della modifica.
- Limite: da una sessione di lavoro non si prova sul telefono vero. La prova finale è sempre l'uso.

## 10. Aperti

- Parte superiore, seduta B: tre tenute del collo contro la mano (davanti, destra, sinistra).
- Equilibrio: figure da rivedere (albero, braccia dell'angelo); tempi di tenuta da provare.
- Vista ridotta del Profilo per chi entra dall'invito (solo app e profilo; i corsi si accendono dopo): serve un modo per riconoscerli senza toccare gli altri iscritti.
- Diario settimanale: oggi mostra solo la parte inferiore.
- Abbonamento a pagamento. **Deciso da Marco il 2 gen 2027: 20 € l'anno, senza mese di prova, per chi si iscrive da quel giorno in poi.** Si vende dal sito, non dagli store: le campagne portano direttamente alla pagina di vendita. Pagamento con Stripe, incassa Syncrolink (come per gli intensivi), prodotto annuale nuovo con la sua etichetta. Da fare, in ordine: traduzione, prodotto su Stripe, pagina di vendita (prima in spagnolo), video per le campagne. Da decidere: cosa succede a chi oggi la usa in prova. Finché il pagamento non esiste, in pagina resta la riga "Area di prova".
- Nome dell'applicazione da vendere, uguale nelle tre lingue: **KataUp** (Marco, 2 gen 2027). Sotto il nome, una riga tradotta che dice cosa fa. Sul portale resta "Rituali a corpo libero" finché non si decide altro.
- Applicazione indipendente dal portale: indirizzo suo, tasto "Installa" (Android), uso senza rete, accesso e abbonamento suoi. Per App Store e Google Play servono in più un involucro e gli account da sviluppatore.
- Spagnolo: pagina d'invito, mail della password, nome dell'icona sulla Home. Poi inglese, tutto insieme (interfaccia, tre parti, voce).
- Video di presentazione in italiano, inglese e spagnolo (Marco, 2 gen 2027).
- Idea: tenere nel repo una copia del codice dei servizi Cloudflare, per non dipendere dal solo pannello.

## 11. Lingue (2 gen 2027)

**Come funziona.** I testi e i dati della pagina restano in italiano: sono anche chiavi (nomi degli esercizi salvati nel diario, ripetizioni fissate, posizione letta dal testo). La traduzione si fa in uscita: tutto quello che va a schermo e tutto quello che dice la voce passa dalla funzione `T()`, che cerca il testo italiano nel dizionario della lingua scelta. Un osservatore della pagina traduce da solo ogni testo che compare, quindi il codice dell'app non va toccato frase per frase.

- **Scelta della lingua:** bottoni Italiano / Español in alto; oppure `?lang=es` nell'indirizzo (utile per i link d'invito). La scelta resta sul telefono. **Senza scelta la pagina prende la lingua del telefono** (Marco, 2 gen 2027): telefono in spagnolo → spagnolo, in qualunque paese; tutte le altre lingue → italiano, finché non c'è l'inglese. Si guarda la lingua impostata sul telefono, non il paese da cui si apre: una pagina web il paese non lo conosce.
- **Dizionario:** `rituali-es.js`. Chiave = frase italiana esatta. **Se si cambia una frase italiana nella pagina, va cambiata uguale anche nel dizionario**, altrimenti quella frase torna in italiano (non si rompe niente).
- **Frasi con i numeri** ("Esercizio 3 di 9", "4 ripetizioni", "Oggi tocca alla seduta B…"): stanno in fondo al dizionario, liste `p` (frase intera) e `q` (pezzo dentro una frase).
- **Voce:** in spagnolo usa le voci spagnole del telefono (`es-ES`), con la sua scelta della voce salvata a parte. Una frase non ancora tradotta, anche solo in parte, si dice intera in italiano con la voce italiana: mai frasi metà e metà.
- **Tempi:** dove l'app calcola i secondi dalla lunghezza della frase, conta la frase tradotta. I comandi spagnoli più lunghi dell'italiano sono stati accorciati.
- **Cosa è tradotto:** interfaccia, diario, messaggi e tutte e tre le parti: inferiore (A, B, C), superiore (A, B) ed equilibrio (A, B, C), con nomi, "Controlla", spiegazioni, comandi a voce, richiami corti, muscoli. Superiore ed equilibrio aggiunti il 2 gen 2027 dopo la prova di Marco ("la voce deve essere in spagnolo per lo spagnolo, in inglese per l'inglese"). **Non ancora:** pagina d'invito, mail, nome sull'icona.
- **Regola per ogni lingua nuova:** la voce parla la lingua scelta in tutte le parti. Una lingua non si pubblica con parti rimaste in italiano.
- **Parole scelte:** seduta e lezione = "sesión"; bacino = "pelvis"; anca = "cadera"; "sul fianco" = "de lado"; "a pancia in giù" = "boca abajo"; "sulla schiena" = "boca arriba"; "a quattro zampe" = "a cuatro patas"; sedere = "trasero" per la posizione e "glúteos" per stringere; "schiaccia la schiena" = "aplasta la espalda"; "il sesso verso l'ombelico" = "el sexo hacia el ombligo"; "Tieni" = "Mantén"; Avvia = "Empezar". Da far rileggere a una persona di madrelingua.

**Come si verifica una lingua.** Pagina vera in un browser di prova con il database finto, lingua `es`: si passano tutte le sedute e tutti gli esercizi, fine seduta, diario, accesso. La pagina tiene l'elenco delle frasi rimaste in italiano in `window.__ritMiss`: deve essere vuoto per le parti tradotte. Poi la stessa prova in italiano, confrontata con la versione di prima: testi e voce devono essere identici.

Verifica del 2 gen 2027: spagnolo, tutte le parti, 0 frasi rimaste in italiano a schermo e 0 nella voce (1.768 frasi dette); italiano identico a prima (1.768 frasi dette, stessi testi, più i due bottoni della lingua). Non provato su un telefono vero: le voci spagnole dipendono dal telefono.
