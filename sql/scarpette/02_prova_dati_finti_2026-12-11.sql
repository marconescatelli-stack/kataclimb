-- ════════════════════════════════════════════════════════════════════════════════════
-- sql/scarpette/02_prova_dati_finti_2026-12-11.sql
-- PROVA dell'avviso alla terza lezione, con dati finti. Si lancia DOPO 01 (applicato) e finisce con
-- ROLLBACK: niente resta nel DB, e gli eventi accodati qui non escono mai (il Worker vede solo i commit).
--
-- Casi:
--   1. adulto alla terza: una persona vera con account e 2 lezioni riceve una terza lezione finta (ieri)
--      → evento alla persona (canale both, ruolo allievo) + push a chi ha tenuto la lezione;
--   2. minore alla terza: bambino finto + genitore finto senza account (email finta .invalid), 3 lezioni
--      → evento al genitore con user_id NULL ed email nel payload (ruolo genitore) + push agli istruttori;
--   3. persona già a 6 senza riga nel registro → 'saltato', nessun evento;
--   4. seconda esecuzione → nessun evento in più.
-- ════════════════════════════════════════════════════════════════════════════════════
BEGIN;

DO $p$
DECLARE
  v_oggi     date := (now() AT TIME ZONE 'Europe/Rome')::date;
  v_bambini  uuid;  v_open uuid;
  v_adulto   uuid;  v_adulto_lead uuid;  v_adulto_user uuid;
  v_gen      uuid;  v_gen_lead uuid;  v_fig uuid;  v_fig_lead uuid;
  v_sei      uuid;  v_sei_lead uuid;
  v_n1 int; v_n2 int; v_ev_prima int; v_ev_dopo int;
  r record;
BEGIN
  SELECT id INTO v_bambini FROM corsi_attivi_settimanali WHERE tipo_corso = 'bambini' AND fascia = 'bambini' AND status = 'attivo' ORDER BY giorno_settimana LIMIT 1;
  SELECT id INTO v_open    FROM corsi_attivi_settimanali WHERE tipo_corso = 'open' AND status = 'attivo' ORDER BY giorno_settimana LIMIT 1;

  -- 1. adulto vero con account, 2 lezioni, nessuna riga nel registro, non minore
  SELECT pd.persona_id, pd.user_id, ld.id INTO v_adulto, v_adulto_user, v_adulto_lead
    FROM profile_data pd JOIN lead_data ld ON ld.persona_id = pd.persona_id
   WHERE pd.user_id IS NOT NULL AND pd.tutore_user_id IS NULL AND pd.staff_role IS NULL
     AND _lezioni_fatte_n(pd.persona_id) = 2
     AND NOT EXISTS (SELECT 1 FROM scarpette_avvisi s WHERE s.persona_id = pd.persona_id)
     AND NOT EXISTS (SELECT 1 FROM crm_relazioni rr WHERE rr.lead_figlio_id = ld.id)
     AND NOT EXISTS (SELECT 1 FROM _lezioni_fatte() l WHERE l.persona_id = pd.persona_id AND l.data_lezione >= v_oggi - 1)
   LIMIT 1;
  IF v_adulto IS NULL THEN RAISE EXCEPTION 'prova: nessun adulto con account a 2 lezioni'; END IF;
  INSERT INTO prenotazioni_prima_lezione (lead_id, slot_id, data_lezione, stato, tipo_prenotazione)
  VALUES (v_adulto_lead, v_open, v_oggi - 1, 'fatto', 'lezione_singola_gruppo');

  -- 2. minore finto, genitore finto senza account
  INSERT INTO persone (nome, cognome, email) VALUES ('ProvaGenitore', 'Scarpette', 'prova.scarpette@example.invalid') RETURNING id INTO v_gen;
  INSERT INTO lead_data (persona_id) VALUES (v_gen) RETURNING id INTO v_gen_lead;
  INSERT INTO persone (nome, cognome) VALUES ('ProvaBimbo', 'Scarpette') RETURNING id INTO v_fig;
  INSERT INTO lead_data (persona_id) VALUES (v_fig) RETURNING id INTO v_fig_lead;
  INSERT INTO crm_relazioni (lead_genitore_id, lead_figlio_id, tipo_relazione, pagante) VALUES (v_gen_lead, v_fig_lead, 'genitore_figlio', true);
  INSERT INTO prenotazioni_prima_lezione (lead_id, slot_id, data_lezione, stato, tipo_prenotazione) VALUES
    (v_fig_lead, v_bambini, v_oggi - 15, 'fatto', 'lezione_singola_gruppo'),
    (v_fig_lead, v_bambini, v_oggi - 8,  'fatto', 'lezione_singola_gruppo'),
    (v_fig_lead, v_bambini, v_oggi - 1,  'fatto', 'lezione_singola_gruppo');

  -- 3. persona finta già a 6
  INSERT INTO persone (nome, cognome) VALUES ('ProvaSei', 'Scarpette') RETURNING id INTO v_sei;
  INSERT INTO lead_data (persona_id) VALUES (v_sei) RETURNING id INTO v_sei_lead;
  INSERT INTO prenotazioni_prima_lezione (lead_id, slot_id, data_lezione, stato, tipo_prenotazione)
  SELECT v_sei_lead, v_bambini, v_oggi - 7 * g, 'fatto', 'lezione_singola_gruppo' FROM generate_series(1, 6) g;

  SELECT count(*) INTO v_ev_prima FROM eventi_notifica WHERE tipo_evento = 'scarpette.terza_lezione';
  v_n1 := _scarpette_terza_lezione_avvisa();
  SELECT count(*) INTO v_ev_dopo FROM eventi_notifica WHERE tipo_evento = 'scarpette.terza_lezione';

  -- controlli
  IF NOT EXISTS (SELECT 1 FROM eventi_notifica WHERE tipo_evento = 'scarpette.terza_lezione' AND user_id = v_adulto_user
                  AND canale = 'both' AND payload->>'ruolo' = 'allievo' AND (payload->>'lezioni')::int = 3) THEN
    RAISE EXCEPTION 'prova 1 FALLITA: nessun evento all''adulto';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM eventi_notifica WHERE tipo_evento = 'scarpette.terza_lezione' AND user_id IS NULL
                  AND canale = 'email' AND payload->>'ruolo' = 'genitore' AND payload->>'email' = 'prova.scarpette@example.invalid'
                  AND payload->>'nome_allievo' = 'ProvaBimbo') THEN
    RAISE EXCEPTION 'prova 2 FALLITA: nessun evento al genitore';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM eventi_notifica WHERE tipo_evento = 'scarpette.terza_lezione' AND payload->>'ruolo' = 'istruttore'
                  AND payload->>'persona_id' = v_fig::text) THEN
    RAISE EXCEPTION 'prova 2 FALLITA: nessuna push agli istruttori del bambino';
  END IF;
  IF EXISTS (SELECT 1 FROM eventi_notifica WHERE tipo_evento = 'scarpette.terza_lezione' AND payload->>'persona_id' = v_sei::text)
     OR NOT EXISTS (SELECT 1 FROM scarpette_avvisi WHERE persona_id = v_sei AND esito = 'saltato') THEN
    RAISE EXCEPTION 'prova 3 FALLITA: la persona a 6 ha avuto un avviso o non è saltata';
  END IF;

  v_n2 := _scarpette_terza_lezione_avvisa();
  IF v_n2 <> 0 OR (SELECT count(*) FROM eventi_notifica WHERE tipo_evento = 'scarpette.terza_lezione') <> v_ev_dopo THEN
    RAISE EXCEPTION 'prova 4 FALLITA: la seconda esecuzione ha accodato altro (% avvisi)', v_n2;
  END IF;
  -- anche dal cron intero: nessun doppione
  PERFORM cron_genera_eventi_mattutini();
  IF (SELECT count(*) FROM eventi_notifica WHERE tipo_evento = 'scarpette.terza_lezione') <> v_ev_dopo THEN
    RAISE EXCEPTION 'prova 4 FALLITA: il cron ha accodato doppioni';
  END IF;

  RAISE NOTICE 'PROVE OK: prima esecuzione % avvisi, % eventi; seconda esecuzione % avvisi, 0 eventi', v_n1, v_ev_dopo - v_ev_prima, v_n2;
  FOR r IN SELECT user_id IS NOT NULL AS con_account, canale, payload FROM eventi_notifica
            WHERE tipo_evento = 'scarpette.terza_lezione' AND created_at >= now() - interval '1 minute' ORDER BY payload->>'ruolo' LOOP
    RAISE NOTICE 'evento: account=% canale=% payload=%', r.con_account, r.canale, r.payload;
  END LOOP;
END
$p$;

ROLLBACK;
