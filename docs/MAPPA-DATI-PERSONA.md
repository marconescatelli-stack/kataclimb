# Mappa dei dati legati alla persona

Prima stesura, 26 dicembre 2026. Chiesta da Marco: "voglio capire se c'è una progettualità, un processo lineare e comprensibile".

**Cos'è.** L'elenco di tutte le tabelle del database del portale (Supabase `wbtougychlhnlcnonqge`) che hanno una colonna `user_id` o `persona_id`, cioè che parlano di una persona. Sono **74 su 125**. Numeri letti dal database il 26/12/2026; le righe sono una stima del database.

**Cosa NON è.** Non è ancora una verifica tabella per tabella. I gruppi qui sotto sono fatti **dal nome** della tabella: dove il contenuto non è stato controllato nel codice, il gruppo può essere sbagliato. Va rivista insieme prima di toccare qualsiasi cosa.

## I due agganci

Una persona è agganciata in due modi diversi:

- **login** (`user_id`): chi entra nel portale con la sua email. Un bambino sotto l'account del genitore non ce l'ha.
- **scheda persona** (`persona_id`): esiste per tutti, anche per chi non ha un login (minori, contatti).

| Aggancio | Tabelle |
|---|---|
| solo login | 35 |
| solo scheda persona | 33 |
| tutti e due | 6 |

Il ponte tra i due è `profile_data` (ha sia `user_id` sia `persona_id`).

## Le tabelle, per argomento

### 1. Chi è la persona

| Tabella | Aggancio | Colonne | Righe |
|---|---|---|---|
| `profile_data` | login e scheda | 60 | 245 |
| `lead_data` | scheda persona | 41 | 977 |
| `lead_richieste` | scheda persona | 13 | 136 |
| `persone_interesse` | scheda persona | 7 | 7 |
| `consensi_persona` | scheda persona | 8 | 6 |
| `consensi_minori` | scheda persona | 10 | 44 |
| `tesseramenti` | scheda persona | 11 | 165 |
| `documenti_scuola` | scheda persona | 12 | 0 |
| `onboarding_memo` | login | 10 | 65 |
| `push_subscriptions` | login | 11 | 1 |

### 2. Cosa ha detto di sé (le sue parole)

| Tabella | Aggancio | Colonne | Righe |
|---|---|---|---|
| `percorso_risposte` | login | 6 | 0 |
| `questionari_valorizzazione` | scheda persona | 12 | 6 |
| `questionari_arrampicatori` | scheda persona | 6 | 3 |
| `sentito_lezione` | scheda persona | 9 | 0 |
| `candidature_percorsi_interiori` | scheda persona | 10 | 1 |
| `segnalazioni_portale` | login | 7 | 0 |
| `domande_iscrizione` | scheda persona | 8 | 2 |

### 3. Cosa ha fatto (lezioni, presenze, pratica)

| Tabella | Aggancio | Colonne | Righe |
|---|---|---|---|
| `iscrizioni_corso` | login | 23 | 361 |
| `iscrizioni_minori` | scheda persona | 14 | 87 |
| `prenotazioni_corso` | login | 20 | 442 |
| `presenze_lezione` | login | 14 | 5 |
| `presenze_abbonati` | scheda persona | 10 | 400 |
| `ingressi_sala` | scheda persona | 14 | 38 |
| `lezioni_private` | login e scheda | 14 | 13 |
| `lista_manovra_sosta` | login e scheda | 14 | 0 |
| `eventi_partecipazioni` | scheda persona | 16 | 12 |
| `event_participants` | login | 4 | 0 |
| `prenotazioni_festa` | scheda persona | 21 | 0 |
| `mobilita_sessioni` | login | 7 | 0 |
| `kata_videos` | login | 18 | 64 |
| `video_presentazione` | login | 12 | 5 |
| `logbook_outings` | login | 6 | 4 |
| `certifications` | login | 7 | 0 |
| `points` | login | 5 | 0 |

### 4. Cosa dice lo staff di lei

| Tabella | Aggancio | Colonne | Righe |
|---|---|---|---|
| `quadro_allievo_voci` | scheda persona | 17 | 80 |
| `osservazioni_allievo` | scheda persona | 27 | 92 |
| `note_accompagnamento` | scheda persona | 7 | 7 |
| `turni_monitor_seguiti` | scheda persona | 4 | 139 |
| `appuntamenti_marco` | login e scheda | 15 | 1 |

### 5. Soldi

| Tabella | Aggancio | Colonne | Righe |
|---|---|---|---|
| `abbonamenti_pagamenti` | scheda persona | 13 | 145 |
| `pagamenti_manuali` | login e scheda | 9 | 91 |
| `pagamenti_manuali_log` | login | 10 | 1 |
| `incassi_stripe` | scheda persona | 19 | 141 |
| `crediti` | login e scheda | 17 | 6 |
| `sconti_applicati` | scheda persona | 14 | 1 |
| `tariffe_private_allievo` | scheda persona | 4 | 1 |
| `salvadanai` | scheda persona | 6 | 1 |
| `salvadanaio` | login | 6 | 0 |
| `salvadanaio_movimenti` | login | 9 | 1 |
| `salvadanaio_righe` | scheda persona | 19 | 0 |
| `scarpette_avvisi` | scheda persona | 7 | 118 |

### 6. Lavoro dello staff (la persona è uno dello staff)

| Tabella | Aggancio | Colonne | Righe |
|---|---|---|---|
| `istruttori` | login | 8 | 10 |
| `istruttori_membri` | login | 3 | 6 |
| `impegni_staff` | login | 24 | 707 |
| `slot_piano_staff` | login | 11 | 42 |
| `staff_disponibilita` | login | 12 | 3 |
| `staff_indisponibilita` | login | 9 | 2 |
| `sala_coperture` | scheda persona | 10 | 52 |
| `tariffe_staff` | login | 4 | 2 |
| `compensi_rettifiche` | login | 8 | 4 |
| `compenso_percentuale_eccezioni` | scheda persona | 10 | 2 |

### 7. Registri del sistema

| Tabella | Aggancio | Colonne | Righe |
|---|---|---|---|
| `email_eventi` | scheda persona | 10 | 5612 |
| `eventi_notifica` | login | 12 | 1273 |
| `allineamento_proposte` | scheda persona | 24 | 199 |

### 8. Copie di sicurezza e tabelle vecchie

| Tabella | Aggancio | Colonne | Righe |
|---|---|---|---|
| `event_participants_bk20260504` | login | 4 | 0 |
| `iscrizioni_corso_bk20260504` | login | 21 | 2 |
| `istruttori_backup_2026_05_22` | login | 7 | 8 |
| `kata_videos_bk20260504` | login | 16 | 17 |
| `kata_videos_bk_premigr_20260610` | login | 16 | 55 |
| `kata_videos_bk_premigr_20261130` | login | 18 | 64 |
| `logbook_outings_bk20260504` | login | 6 | 0 |
| `profiles_bk20260504` | login | 17 | 17 |
| `profiles_legacy` | login | 17 | 15 |
| `quadro_allievo_voci_bk_20261130` | scheda persona | 17 | 55 |

## Cose che saltano all'occhio

Sono osservazioni dal nome e dai numeri, **da verificare**, non decisioni.

1. **Dieci tabelle sono copie di sicurezza o versioni vecchie** (gruppo 8). Non servono al portale di oggi. Per la regola primaria del progetto non si cancellano senza l'approvazione di Marco: si decide insieme se archiviarle.
2. **Salvadanaio: quattro tabelle** (`salvadanai`, `salvadanaio`, `salvadanaio_movimenti`, `salvadanaio_righe`), due agganciate al login e due alla scheda, tre quasi vuote. Probabile sovrapposizione tra una versione vecchia e una nuova.
3. **Partecipazione agli eventi: due tabelle** (`event_participants` vuota, `eventi_partecipazioni` con dati). La prima sembra superata.
4. **Presenze: tre posti** (`presenze_lezione`, `presenze_abbonati`, `ingressi_sala`), più lo stato dentro `prenotazioni_corso`. Può essere giusto così (cose diverse), ma va scritto quale vale per cosa.
5. **Le parole della persona stanno in sette tabelle** (gruppo 2), nate in momenti diversi: quattro sulla scheda persona, due sul login (quelle del 26 dicembre), una sulla scheda (`domande_iscrizione`). È il punto dove far convergere ha più senso, perché è quello che la persona deve poter rileggere in un posto solo.
6. **Le tre tabelle nuove del 26 dicembre** (`mobilita_sessioni`, `segnalazioni_portale`, `percorso_risposte`) sono agganciate al login. Un minore senza login suo non può usarle.

## Come far convergere, senza rischi

Unire le tabelle spostando i dati è l'operazione più rischiosa che si possa fare su un database in produzione. Si può ottenere lo stesso risultato per gradi:

1. **Prima si legge insieme, poi si unisce.** Una vista unica "le parole della persona" che legge dalle sette tabelle del gruppo 2 e le mostra in fila, per data, nel Profilo e nel fascicolo. I dati restano dove sono; la persona e lo staff vedono un posto solo.
2. **Poi si decide dove si scrive da ora in poi.** Le domande nuove vanno tutte in `percorso_risposte`; i questionari vecchi restano in sola lettura.
3. **Solo alla fine, e solo se serve, si spostano i dati vecchi**, una tabella alla volta, con copia prima e verifica dopo.

## Regola per il futuro (proposta, da approvare)

- Ogni dato nuovo che riguarda una persona va in **un posto solo**, con un nome che dice cosa c'è dentro.
- Prima di creare una tabella si guarda questa mappa: se il dato ha già una casa, si usa quella.
- La persona deve poter **rileggere dal suo Profilo** quello che ha detto e fatto.
- Quando nasce una tabella nuova, si aggiunge una riga qui, nello stesso lavoro.
- Le risposte e le parole della persona non si sovrascrivono: si aggiunge, con la data.
