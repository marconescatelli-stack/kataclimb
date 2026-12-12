-- ════════════════════════════════════════════════════════════════════════════════════
-- sql/scarpette/04_prova_referente_dati_finti_2026-12-11.sql
-- PROVA di 03 (_referente_notifica ai genitori), con dati finti. Si lancia DOPO 03 applicato e finisce con
-- ROLLBACK: niente resta nel DB e gli eventi accodati qui non escono mai (il Worker vede solo i commit).
--
-- Casi:
--   1. bambino con profilo sotto il genitore (tutore) → il genitore, via_genitore, nome del genitore;
--   2. lo stesso bambino, dal cron: una Lezione Privata Bambini finta domani → promemoria.prima_lezione
--      all'account del genitore con "nome" del genitore e via_genitore = true;
--   3. bambino finto con genitore finto, nessun account → nessun destinatario (come prima);
--   4. adulto con account → il suo account, via_genitore = false (come prima);
--   5. minore con account proprio e genitore senza account → il suo account (come prima).
-- ════════════════════════════════════════════════════════════════════════════════════
BEGIN;

DO $p$
DECLARE
  v_oggi    date := CURRENT_DATE;   -- il blocco 4 del cron usa CURRENT_DATE + 1
  v_fig     uuid; v_fig_lead uuid; v_tutore uuid; v_nome_tutore text;
  v_slot    uuid;
  v_g uuid; v_g_lead uuid; v_b uuid; v_b_lead uuid;
  v_adulto  uuid; v_adulto_user uuid;
  v_teen    uuid; v_teen_user uuid;
  d record;
BEGIN
  -- 1. un bambino con tutore (il genitore ha un account)
  SELECT pd.persona_id, pd.tutore_user_id, pg.nome, ld.id INTO v_fig, v_tutore, v_nome_tutore, v_fig_lead
    FROM profile_data pd
    JOIN profile_data pdg ON pdg.user_id = pd.tutore_user_id
    JOIN persone pg ON pg.id = pdg.persona_id
    JOIN lead_data ld ON ld.persona_id = pd.persona_id
   WHERE pd.tutore_user_id IS NOT NULL AND pd.user_id IS NOT NULL
   LIMIT 1;
  IF v_fig IS NULL THEN RAISE EXCEPTION 'prova: nessun bambino con tutore'; END IF;
  SELECT * INTO d FROM _referente_notifica(v_fig);
  IF d.user_id IS DISTINCT FROM v_tutore OR NOT d.via_genitore OR d.nome_genitore IS DISTINCT FROM v_nome_tutore THEN
    RAISE EXCEPTION 'prova 1 FALLITA: % / % / %', d.user_id, d.via_genitore, d.nome_genitore;
  END IF;
  RAISE NOTICE 'prova 1 OK: bambino con tutore → genitore (%)', v_nome_tutore;

  -- 2. dal cron: Lezione Privata Bambini finta domani
  SELECT id INTO v_slot FROM corsi_attivi_settimanali WHERE tipo_corso = 'prima_lezione_privata' AND status = 'attivo' LIMIT 1;
  IF v_slot IS NULL THEN RAISE EXCEPTION 'prova: nessun orario di Lezione Privata Bambini attivo'; END IF;
  INSERT INTO prenotazioni_prima_lezione (lead_id, slot_id, data_lezione, stato) VALUES (v_fig_lead, v_slot, v_oggi + 1, 'prenotato');
  PERFORM cron_genera_eventi_mattutini();
  IF NOT EXISTS (SELECT 1 FROM eventi_notifica e
                  WHERE e.tipo_evento = 'promemoria.prima_lezione' AND e.user_id = v_tutore
                    AND (e.payload->>'via_genitore')::boolean AND e.payload->>'nome' = v_nome_tutore
                    AND e.payload->>'nome_lezione' = 'Lezione Privata Bambini'
                    AND e.created_at >= now()) THEN
    RAISE EXCEPTION 'prova 2 FALLITA: il promemoria della Lezione Privata Bambini non è andato al genitore';
  END IF;
  RAISE NOTICE 'prova 2 OK: promemoria della Lezione Privata Bambini all''account del genitore, payload %',
    (SELECT payload FROM eventi_notifica WHERE tipo_evento = 'promemoria.prima_lezione' AND user_id = v_tutore AND created_at >= now() LIMIT 1);

  -- 3. bambino e genitore finti, nessun account
  INSERT INTO persone (nome, cognome, email) VALUES ('ProvaGenitore', 'Referente', 'prova.referente@example.invalid') RETURNING id INTO v_g;
  INSERT INTO lead_data (persona_id) VALUES (v_g) RETURNING id INTO v_g_lead;
  INSERT INTO persone (nome, cognome) VALUES ('ProvaBimbo', 'Referente') RETURNING id INTO v_b;
  INSERT INTO lead_data (persona_id) VALUES (v_b) RETURNING id INTO v_b_lead;
  INSERT INTO crm_relazioni (lead_genitore_id, lead_figlio_id, tipo_relazione, pagante) VALUES (v_g_lead, v_b_lead, 'genitore_figlio', true);
  SELECT * INTO d FROM _referente_notifica(v_b);
  IF d.user_id IS NOT NULL OR d.via_genitore OR d.nome_genitore IS DISTINCT FROM 'ProvaGenitore' THEN
    RAISE EXCEPTION 'prova 3 FALLITA: % / % / %', d.user_id, d.via_genitore, d.nome_genitore;
  END IF;
  RAISE NOTICE 'prova 3 OK: senza account nessun destinatario, nome del genitore per lo staff';

  -- 4. adulto con account
  SELECT pd.persona_id, pd.user_id INTO v_adulto, v_adulto_user
    FROM profile_data pd JOIN lead_data ld ON ld.persona_id = pd.persona_id
   WHERE pd.user_id IS NOT NULL AND pd.tutore_user_id IS NULL
     AND NOT EXISTS (SELECT 1 FROM crm_relazioni r WHERE r.lead_figlio_id = ld.id)
   LIMIT 1;
  SELECT * INTO d FROM _referente_notifica(v_adulto);
  IF d.user_id IS DISTINCT FROM v_adulto_user OR d.via_genitore THEN
    RAISE EXCEPTION 'prova 4 FALLITA: % / %', d.user_id, d.via_genitore;
  END IF;
  RAISE NOTICE 'prova 4 OK: adulto → il suo account';

  -- 5. minore con account proprio e nessun genitore con account
  SELECT pd.persona_id, pd.user_id INTO v_teen, v_teen_user
    FROM profile_data pd JOIN lead_data ldf ON ldf.persona_id = pd.persona_id
    JOIN crm_relazioni r ON r.lead_figlio_id = ldf.id AND r.tipo_relazione = 'genitore_figlio'
   WHERE pd.user_id IS NOT NULL AND pd.tutore_user_id IS NULL
     AND NOT EXISTS (SELECT 1 FROM crm_relazioni r2 JOIN lead_data ldg ON ldg.id = r2.lead_genitore_id
                       JOIN profile_data pdg ON pdg.persona_id = ldg.persona_id
                      WHERE r2.lead_figlio_id = ldf.id AND pdg.user_id IS NOT NULL)
   LIMIT 1;
  IF v_teen IS NULL THEN
    RAISE NOTICE 'prova 5 saltata: nessun minore con account proprio e genitore senza account';
  ELSE
    SELECT * INTO d FROM _referente_notifica(v_teen);
    IF d.user_id IS DISTINCT FROM v_teen_user OR d.via_genitore THEN
      RAISE EXCEPTION 'prova 5 FALLITA: % / %', d.user_id, d.via_genitore;
    END IF;
    RAISE NOTICE 'prova 5 OK: minore senza genitore con account → il suo account, come prima';
  END IF;
END
$p$;

ROLLBACK;
