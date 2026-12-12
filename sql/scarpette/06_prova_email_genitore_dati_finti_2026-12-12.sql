-- ════════════════════════════════════════════════════════════════════════════════════
-- sql/scarpette/06_prova_email_genitore_dati_finti_2026-12-12.sql
-- PROVA di 05 con prenotazioni finte. Si lancia DOPO 05 applicato e finisce con ROLLBACK: niente resta nel DB
-- e gli eventi accodati qui non escono mai (il Worker vede solo i commit).
--
-- Casi:
--   1. minore con genitore senza account (uno dei 16), Prima Lezione Bambini (6–11) finta domani:
--      promemoria.prima_lezione con user_id NULL, canale email, email e nome del genitore nel payload;
--   2. lo stesso minore, Prima Lezione finta ieri con presenza: questionario.prima_lezione, stessa regola;
--   3. lo stesso minore, prenotazione di domani spostata: prima_lezione.spostata, stessa regola;
--   4. lo stesso minore, Prima Lezione finta oggi più tardi (se c'è ancora un orario oggi):
--      come_arrivare.prima_lezione, stessa regola;
--   5. minore con genitore con account (i 26 dello 03): come dopo lo 03, all'account del genitore, canale both,
--      nessuna email nel payload;
--   6. adulto con account: invariato, al suo account, canale both, nessuna email nel payload;
--   7. secondo giro del cron: nessun evento in più.
-- ════════════════════════════════════════════════════════════════════════════════════
BEGIN;

DO $p$
DECLARE
  v_oggi date := CURRENT_DATE;        -- come il cron
  v_slot uuid; v_slot_oggi uuid;
  v_min_lead uuid; v_min_persona uuid; v_gen_nome text; v_gen_email text;
  v_tut_lead uuid; v_tut_user uuid;
  v_adu_lead uuid; v_adu_user uuid;
  v_ppl_domani uuid; v_ppl_ieri uuid; v_ppl_oggi uuid;
  v_nuova date;
  v_n1 bigint; v_n2 bigint;
  e record;
BEGIN
  IF EXISTS (SELECT 1 FROM giorni_chiusi WHERE data IN (v_oggi - 1, v_oggi + 1)) THEN
    RAISE EXCEPTION 'prova: ieri o domani l''Accademia è chiusa, rilanciare un altro giorno';
  END IF;

  -- un orario di Prima Lezione Bambini (6–11) con posto domani e ieri
  SELECT cas.id INTO v_slot FROM corsi_attivi_settimanali cas
   WHERE cas.tipo_corso = 'prima_lezione_bambini' AND cas.status = 'attivo'
     AND NOT EXISTS (SELECT 1 FROM slot_chiusure sc WHERE sc.slot_id = cas.id AND sc.data IN (v_oggi - 1, v_oggi + 1))
   ORDER BY (SELECT count(*) FROM prenotazioni_prima_lezione x WHERE x.slot_id = cas.id AND x.data_lezione IN (v_oggi - 1, v_oggi + 1)
              AND x.stato IN ('prenotato','fatto','no_show','in_attesa_pagamento'))
   LIMIT 1;
  IF v_slot IS NULL THEN RAISE EXCEPTION 'prova: nessun orario di Prima Lezione Bambini (6–11) attivo'; END IF;

  -- i tre protagonisti (persone vere, prenotazioni finte: tutto torna indietro col ROLLBACK)
  SELECT ld.id, ld.persona_id, f.nome_genitore, f.email_genitore INTO v_min_lead, v_min_persona, v_gen_nome, v_gen_email
    FROM profile_data pd JOIN lead_data ld ON ld.persona_id = pd.persona_id
    CROSS JOIN LATERAL _referente_notifica_famiglia(pd.persona_id) f
   WHERE f.user_id IS NULL AND f.email_genitore IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM prenotazioni_prima_lezione x WHERE x.lead_id = ld.id AND x.data_lezione BETWEEN v_oggi - 1 AND v_oggi + 8)
   LIMIT 1;
  IF v_min_lead IS NULL THEN RAISE EXCEPTION 'prova: nessun minore con genitore senza account'; END IF;

  SELECT ld.id, f.user_id INTO v_tut_lead, v_tut_user
    FROM profile_data pd JOIN lead_data ld ON ld.persona_id = pd.persona_id
    CROSS JOIN LATERAL _referente_notifica_famiglia(pd.persona_id) f
   WHERE pd.tutore_user_id IS NOT NULL AND f.via_genitore AND f.user_id = pd.tutore_user_id
     AND NOT EXISTS (SELECT 1 FROM prenotazioni_prima_lezione x WHERE x.lead_id = ld.id AND x.data_lezione = v_oggi + 1)
   LIMIT 1;

  SELECT ld.id, pd.user_id INTO v_adu_lead, v_adu_user
    FROM profile_data pd JOIN lead_data ld ON ld.persona_id = pd.persona_id
   WHERE pd.user_id IS NOT NULL AND pd.tutore_user_id IS NULL
     AND NOT EXISTS (SELECT 1 FROM crm_relazioni r WHERE r.lead_figlio_id = ld.id)
     AND NOT EXISTS (SELECT 1 FROM prenotazioni_prima_lezione x WHERE x.lead_id = ld.id AND x.data_lezione = v_oggi + 1)
   LIMIT 1;

  INSERT INTO prenotazioni_prima_lezione (lead_id, slot_id, data_lezione, stato)
  VALUES (v_min_lead, v_slot, v_oggi + 1, 'prenotato') RETURNING id INTO v_ppl_domani;
  INSERT INTO prenotazioni_prima_lezione (lead_id, slot_id, data_lezione, stato, presente)
  VALUES (v_min_lead, v_slot, v_oggi - 1, 'fatto', true) RETURNING id INTO v_ppl_ieri;
  INSERT INTO prenotazioni_prima_lezione (lead_id, slot_id, data_lezione, stato) VALUES (v_tut_lead, v_slot, v_oggi + 1, 'prenotato');
  INSERT INTO prenotazioni_prima_lezione (lead_id, slot_id, data_lezione, stato) VALUES (v_adu_lead, v_slot, v_oggi + 1, 'prenotato');

  -- un orario di oggi non ancora iniziato, per "come arrivare"
  SELECT cas.id INTO v_slot_oggi FROM corsi_attivi_settimanali cas
   WHERE cas.tipo_corso = 'prima_lezione_bambini' AND cas.status = 'attivo'
     AND now() < (v_oggi + cas.ora_inizio) AT TIME ZONE 'Europe/Rome'
     AND NOT EXISTS (SELECT 1 FROM giorni_chiusi g WHERE g.data = v_oggi)
     AND NOT EXISTS (SELECT 1 FROM slot_chiusure sc WHERE sc.slot_id = cas.id AND sc.data = v_oggi)
   LIMIT 1;
  IF v_slot_oggi IS NOT NULL THEN
    INSERT INTO prenotazioni_prima_lezione (lead_id, slot_id, data_lezione, stato)
    VALUES (v_min_lead, v_slot_oggi, v_oggi, 'prenotato') RETURNING id INTO v_ppl_oggi;
  END IF;

  PERFORM cron_genera_eventi_mattutini();

  -- 1. promemoria al genitore senza account
  SELECT * INTO e FROM eventi_notifica WHERE dedup_key = 'promemoria.prima_lezione:' || v_ppl_domani || ':' || (v_oggi + 1);
  IF e.id IS NULL OR e.user_id IS NOT NULL OR e.canale <> 'email' OR e.payload->>'email' IS DISTINCT FROM v_gen_email
     OR e.payload->>'nome' IS DISTINCT FROM v_gen_nome OR NOT (e.payload->>'via_genitore')::boolean THEN
    RAISE EXCEPTION 'prova 1 FALLITA: %', row_to_json(e);
  END IF;
  RAISE NOTICE 'prova 1 OK: promemoria.prima_lezione → mail al genitore (%), canale %, payload senza email: %',
    v_gen_nome, e.canale, e.payload - 'email';

  -- 2. questionario al genitore senza account
  SELECT * INTO e FROM eventi_notifica WHERE dedup_key = 'questionario.prima_lezione:' || v_ppl_ieri;
  IF e.id IS NULL OR e.user_id IS NOT NULL OR e.canale <> 'email' OR e.payload->>'email' IS DISTINCT FROM v_gen_email
     OR NOT (e.payload->>'via_genitore')::boolean THEN
    RAISE EXCEPTION 'prova 2 FALLITA: %', row_to_json(e);
  END IF;
  RAISE NOTICE 'prova 2 OK: questionario.prima_lezione → mail al genitore, link con prenotazione_id %', e.payload->>'prenotazione_id';

  -- 4. come arrivare (solo se oggi c'è ancora un orario)
  IF v_ppl_oggi IS NULL THEN
    RAISE NOTICE 'prova 4 saltata: oggi non c''è più un orario di Prima Lezione Bambini (6–11) da iniziare';
  ELSE
    SELECT * INTO e FROM eventi_notifica WHERE dedup_key = 'come_arrivare.prima_lezione:' || v_ppl_oggi || ':' || v_oggi;
    IF e.id IS NULL OR e.user_id IS NOT NULL OR e.canale <> 'email' OR e.payload->>'email' IS DISTINCT FROM v_gen_email THEN
      RAISE EXCEPTION 'prova 4 FALLITA: %', row_to_json(e);
    END IF;
    RAISE NOTICE 'prova 4 OK: come_arrivare.prima_lezione → mail al genitore';
  END IF;

  -- 5. minore con genitore con account: come dopo lo 03
  IF v_tut_lead IS NULL THEN
    RAISE NOTICE 'prova 5 saltata: nessun minore con tutore libero domani';
  ELSE
    SELECT en.* INTO e FROM eventi_notifica en JOIN prenotazioni_prima_lezione x
      ON en.dedup_key = 'promemoria.prima_lezione:' || x.id || ':' || x.data_lezione
     WHERE x.lead_id = v_tut_lead AND x.data_lezione = v_oggi + 1;
    IF e.id IS NULL OR e.user_id IS DISTINCT FROM v_tut_user OR e.canale <> 'both' OR e.payload ? 'email'
       OR NOT (e.payload->>'via_genitore')::boolean THEN
      RAISE EXCEPTION 'prova 5 FALLITA: %', row_to_json(e);
    END IF;
    RAISE NOTICE 'prova 5 OK: minore con genitore con account → account del genitore, canale both, nessuna email nel payload';
  END IF;

  -- 6. adulto: invariato
  SELECT en.* INTO e FROM eventi_notifica en JOIN prenotazioni_prima_lezione x
    ON en.dedup_key = 'promemoria.prima_lezione:' || x.id || ':' || x.data_lezione
   WHERE x.lead_id = v_adu_lead AND x.data_lezione = v_oggi + 1;
  IF e.id IS NULL OR e.user_id IS DISTINCT FROM v_adu_user OR e.canale <> 'both' OR e.payload ? 'email'
     OR (e.payload->>'via_genitore')::boolean THEN
    RAISE EXCEPTION 'prova 6 FALLITA: %', row_to_json(e);
  END IF;
  RAISE NOTICE 'prova 6 OK: adulto → il suo account, canale both, nessuna email nel payload';

  -- 7. secondo giro del cron: nessun doppione
  SELECT count(*) INTO v_n1 FROM eventi_notifica;
  PERFORM cron_genera_eventi_mattutini();
  SELECT count(*) INTO v_n2 FROM eventi_notifica;
  IF v_n2 <> v_n1 THEN RAISE EXCEPTION 'prova 7 FALLITA: il secondo giro ha accodato % eventi', v_n2 - v_n1; END IF;
  RAISE NOTICE 'prova 7 OK: secondo giro del cron, nessun evento in più';

  -- 3. spostamento della prenotazione di domani (trigger)
  SELECT d::date INTO v_nuova FROM generate_series(v_oggi + 2, v_oggi + 8, interval '1 day') d
   WHERE NOT EXISTS (SELECT 1 FROM giorni_chiusi g WHERE g.data = d::date)
     AND NOT EXISTS (SELECT 1 FROM slot_chiusure sc WHERE sc.slot_id = v_slot AND sc.data = d::date)
   ORDER BY d LIMIT 1;
  UPDATE prenotazioni_prima_lezione SET data_lezione = v_nuova WHERE id = v_ppl_domani;
  SELECT * INTO e FROM eventi_notifica WHERE dedup_key = 'prima_lezione.spostata:' || v_ppl_domani || ':' || v_nuova || ':' || v_slot;
  IF e.id IS NULL OR e.user_id IS NOT NULL OR e.canale <> 'email' OR e.payload->>'email' IS DISTINCT FROM v_gen_email
     OR NOT (e.payload->>'via_genitore')::boolean THEN
    RAISE EXCEPTION 'prova 3 FALLITA: %', row_to_json(e);
  END IF;
  RAISE NOTICE 'prova 3 OK: prima_lezione.spostata → mail al genitore, payload senza email: %', e.payload - 'email';
END
$p$;

ROLLBACK;
