# MASTER — Rituali a corpo libero

Documento di riferimento unico per l'applicazione "Rituali a corpo libero". Stato al **1 gennaio 2027**.
Si aggiorna a ogni modifica dell'app: cosa è cambiato, dove, cosa è online e cosa no. Qui non vanno nomi, mail o dati delle persone che la usano.

## 1. Cos'è

Pratica guidata a corpo libero dentro il portale KataClimb: una figura 3D mostra il movimento, una voce accompagna, un diario tiene traccia delle sedute. Nata come percorso per bacino e anche, poi estesa a collo-spalle-scapole e all'equilibrio.

- È un'applicazione **KataClimb** (il metodo). Non è un corso dell'Accademia RCC.
- Oggi è in **area di prova**: chi la usa è invitato, non paga, e sarà avvisato prima che diventi a pagamento. Nessun pagamento parte in automatico (decisione di Marco, 1 gen 2027).
- Lingua: italiano. Spagnolo e inglese più avanti.

## 2. File

| File | Cosa fa |
|---|---|
| `mobilita-bacino-anche.html` | L'applicazione: figura, voce, sedute, diario. Richiede l'accesso. |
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

## 7. Cosa è online e cosa no (1 gen 2027)

**In produzione (kataclimb.com):**
- le tre parti, con superiore ed equilibrio visibili solo al creator;
- equilibrio in una seduta sola (con l'angelo);
- salvataggio del diario che si riprova fino a tre volte, tiene da parte la lezione sul telefono se non passa e la salva alla riapertura; schermata finale che si chiude da sola;
- riga "Area di prova";
- pagina d'invito con la strada per chi ha già un accesso.

**Solo su dev (da pubblicare con il sì di Marco):**
- seduta segnata come fatta solo se almeno il 60% è stato eseguito davvero; stato "iniziata"; bottone "Non l'ho fatta, stavo solo guardando";
- equilibrio in tre sedute A/B/C con il muro disegnato;
- diario delle parti nuove e nota per esercizio dell'equilibrio;
- seduta B del bacino: cerchi sul fianco che cambiano verso a ogni giro; appoggio su una gamba con primo giro più corto (30 s, poi 60 s).

## 8. Errori incontrati e rimedi

| Data | Cosa è successo | Causa | Rimedio |
|---|---|---|---|
| 29 dic 2026 | Figure sparite nelle sedute nuove (restava solo il piano con la freccia) | alle liste dei comandi nuove mancava la durata del ciclo | corretto, più una rete di sicurezza. **Le figure si verificano sempre dalla pagina vera**, non passando i valori a mano |
| 29 dic 2026 | Il telefono mostrava la pagina vecchia | le pagine restano in memoria 10 minuti | chiudere e riaprire; per forzare, aggiungere `?v=numero` all'indirizzo |
| 30 dic 2026 – 1 gen 2027 | A fine lezione "Non sono riuscito a segnarlo": la seduta non si salvava e la volta dopo veniva riproposta la stessa | dal telefono la scrittura non arrivava al database. Causa più probabile, non dimostrata: collegamento fermo per tutta la seduta, caduto al momento di scrivere | salvataggio che si riprova e lezione tenuta da parte (PR 403). Da confermare con l'uso |
| 1 gen 2027 | Invito: "Non sono riuscito a creare l'accesso" a chi aveva già un account | il servizio cercava l'account con un filtro per mail che Supabase ignora: vedeva solo i primi 50 account | servizio v1.7: la ricerca scorre tutto l'elenco. Nella pagina d'invito, strada "Password dimenticata?" (PR 405) |

## 9. Come si verifica

- Sintassi: estrarre gli script della pagina e passarli a `node --check`.
- Figure e tempi: aprire la pagina vera in un browser di prova, con il database finto, e guardare ogni esercizio di ogni seduta. Controllare che la voce non venga tagliata.
- Salvataggio: imitare il guasto (prima scrittura fallita, poi buona; rete assente e poi tornata).
- Dopo ogni pubblicazione: scaricare la pagina da kataclimb.com con `?v=numero` e cercare un segno della modifica.
- Limite: da una sessione di lavoro non si prova sul telefono vero. La prova finale è sempre l'uso.

## 10. Aperti

- Pubblicare le modifiche ferme su dev (§7).
- Parte superiore, seduta B: tre tenute del collo contro la mano (davanti, destra, sinistra).
- Equilibrio: figure da rivedere (albero, braccia dell'angelo); tempi di tenuta da provare.
- Vista ridotta del Profilo per chi entra dall'invito (solo app e profilo; i corsi si accendono dopo): serve un modo per riconoscerli senza toccare gli altri iscritti.
- Diario settimanale: oggi mostra solo la parte inferiore.
- Abbonamento a pagamento (italiano, inglese, spagnolo), applicazione indipendente dal portale: prezzo, chi vende, durata della prova da decidere con il commercialista.
- Traduzione in spagnolo, poi inglese.
- Idea: tenere nel repo una copia del codice dei servizi Cloudflare, per non dipendere dal solo pannello.
