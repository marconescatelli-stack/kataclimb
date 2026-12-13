-- ════════════════════════════════════════════════════════════════════════════════════
-- sql/questionario/02_prova.sql   (12 dic 2026)
-- PROVA di 01 con dati finti. Si lancia DOPO 01 applicato (con COMMIT) e finisce con ROLLBACK: niente resta
-- nel DB e gli eventi accodati qui non escono mai (il Worker vede solo i commit; la sveglia net.http_post
-- di salva_questionario_prima sta nella stessa transazione e torna indietro anche lei).
-- Nessun indirizzo vero riceve niente.
--
-- Casi (prenotazioni finte di una Prima Lezione già passata, presenza segnata):
--   1. adulto con account (persona vera, prenotazione finta): tutto come oggi. Contesto minore false,
--      sì → offerta.open accodata, proposta_accodata true, avviso staff senza campi nuovi, canale push;
--   2. bambino finto con genitore finto ("Provagenitore", telefono finto), sì:
--      contesto minore true, fascia bambino, nome_genitore, nessuna email/telefono/cognome nel JSON;
--      nessuna offerta.open, proposta_accodata false, segreteria_avvisata true;
--      avviso staff con minore, fascia, nome e telefono del genitore, domande_genitore = g5, canale both;
--   3. minore vero con account proprio (se c'è), sì: nessuna offerta.open nemmeno col suo account;
--   4. ragazzo finto, "non ora": fascia ragazzo, niente segreteria_avvisata, vuole_proposta false;
--   5. bambino finto con genitore chiamato "Famiglia": nome_genitore NULL (saluto "Ciao,");
--   6. secondo invio del caso 2: errore gia_compilato, contesto gia_compilato true, nessun evento in più.
-- ════════════════════════════════════════════════════════════════════════════════════
BEGIN;

DO $p$
DECLARE
  v_slot uuid; v_data date;
  v_adu_lead uuid; v_adu_user uuid; v_adu_persona uuid;
  v_min3_lead uuid; v_min3_persona uuid;
  v_g uuid; v_b uuid; v_lg uuid; v_lb uuid;
  v_ppl_adu uuid; v_ppl_bam uuid; v_ppl_min3 uuid; v_ppl_rag uuid; v_ppl_fam uuid;
  v_pers_bam uuid; v_pers_rag uuid; v_pers_fam uuid;
  v_ctx jsonb; v_out jsonb; v_n bigint;
  e record;
  v_r_adulto jsonb := '{"d1":"prova d1","d2":"prova d2","d7":"prova d7"}';
  v_r_gen    jsonb := '{"g1":"prova g1","g2":"prova g2","g3":"","g4":"prova g4","g5":"Possiamo fare a turni io e l''altro genitore?","versione":"genitore"}';
BEGIN
  -- un orario di Prima Lezione Genitori (capienza 6) e un giorno passato senza prenotazioni né chiusure: i 5 casi ci stanno
  -- (la Prima Lezione Bambini (6–11) ha capienza 4: la prova non trovava posto)
  SELECT cas.id, d::date INTO v_slot, v_data
    FROM corsi_attivi_settimanali cas
    CROSS JOIN generate_series(CURRENT_DATE - 30, CURRENT_DATE - 1, interval '1 day') d
   WHERE cas.tipo_corso = 'prima_lezione_genitori' AND cas.status = 'attivo'
     AND COALESCE(cas.capienza_max, 6) >= 5
     AND NOT EXISTS (SELECT 1 FROM giorni_chiusi g WHERE g.data = d::date)
     AND NOT EXISTS (SELECT 1 FROM slot_chiusure sc WHERE sc.slot_id = cas.id AND sc.data = d::date)
     AND NOT EXISTS (SELECT 1 FROM prenotazioni_prima_lezione x WHERE x.slot_id = cas.id AND x.data_lezione = d::date)
   ORDER BY d DESC LIMIT 1;
  IF v_slot IS NULL THEN RAISE EXCEPTION 'prova: nessun orario libero negli ultimi 30 giorni'; END IF;

  -- adulto vero con account, mai avuto un offerta.open (altrimenti il dedup lo nasconde)
  SELECT ld.id, pd.user_id, ld.persona_id INTO v_adu_lead, v_adu_user, v_adu_persona
    FROM profile_data pd JOIN lead_data ld ON ld.persona_id = pd.persona_id
    CROSS JOIN LATERAL _scarpette_destinatario(pd.persona_id) s
   WHERE pd.user_id IS NOT NULL AND pd.tutore_user_id IS NULL AND NOT s.via_genitore
     AND NOT EXISTS (SELECT 1 FROM eventi_notifica en WHERE en.dedup_key = 'offerta.open:' || pd.user_id::text)
   LIMIT 1;
  IF v_adu_lead IS NULL THEN RAISE EXCEPTION 'prova: nessun adulto con account senza offerta.open'; END IF;

  -- minore vero con account proprio (caso 3, facoltativo)
  SELECT ld.id, ld.persona_id INTO v_min3_lead, v_min3_persona
    FROM profile_data pd JOIN lead_data ld ON ld.persona_id = pd.persona_id
    CROSS JOIN LATERAL _scarpette_destinatario(pd.persona_id) s
   WHERE pd.user_id IS NOT NULL AND s.via_genitore
   LIMIT 1;

  -- famiglie finte: genitore + figlio, relazione genitore_figlio
  INSERT INTO persone (nome, cognome, email, telefono) VALUES ('Provagenitore', 'Finto', NULL, '+39 000 0000001') RETURNING id INTO v_g;
  INSERT INTO persone (nome, cognome) VALUES ('Provabimbo', 'Finto') RETURNING id INTO v_b;
  INSERT INTO lead_data (persona_id, fascia) VALUES (v_g, 'adulto') RETURNING id INTO v_lg;
  INSERT INTO lead_data (persona_id, fascia) VALUES (v_b, 'bambino') RETURNING id INTO v_lb;
  INSERT INTO crm_relazioni (lead_genitore_id, lead_figlio_id, tipo_relazione, pagante) VALUES (v_lg, v_lb, 'genitore_figlio', true);
  v_pers_bam := v_b;
  INSERT INTO prenotazioni_prima_lezione (lead_id, slot_id, data_lezione, stato, presente)
  VALUES (v_lb, v_slot, v_data, 'fatto', true) RETURNING id INTO v_ppl_bam;

  INSERT INTO persone (nome, cognome, telefono) VALUES ('Provagenitrice', 'Finta', '+39 000 0000002') RETURNING id INTO v_g;
  INSERT INTO persone (nome, cognome) VALUES ('Provaragazzo', 'Finto') RETURNING id INTO v_b;
  INSERT INTO lead_data (persona_id, fascia) VALUES (v_g, 'adulto') RETURNING id INTO v_lg;
  INSERT INTO lead_data (persona_id, fascia) VALUES (v_b, 'ragazzo') RETURNING id INTO v_lb;
  INSERT INTO crm_relazioni (lead_genitore_id, lead_figlio_id, tipo_relazione, pagante) VALUES (v_lg, v_lb, 'genitore_figlio', true);
  v_pers_rag := v_b;
  INSERT INTO prenotazioni_prima_lezione (lead_id, slot_id, data_lezione, stato, presente)
  VALUES (v_lb, v_slot, v_data, 'fatto', true) RETURNING id INTO v_ppl_rag;

  INSERT INTO persone (nome, cognome, telefono) VALUES ('Famiglia', NULL, '+39 000 0000003') RETURNING id INTO v_g;
  INSERT INTO persone (nome, cognome) VALUES ('Provafamiglia', 'Finto') RETURNING id INTO v_b;
  INSERT INTO lead_data (persona_id, fascia) VALUES (v_g, 'adulto') RETURNING id INTO v_lg;
  INSERT INTO lead_data (persona_id, fascia) VALUES (v_b, 'bambino') RETURNING id INTO v_lb;
  INSERT INTO crm_relazioni (lead_genitore_id, lead_figlio_id, tipo_relazione, pagante) VALUES (v_lg, v_lb, 'genitore_figlio', true);
  v_pers_fam := v_b;
  INSERT INTO prenotazioni_prima_lezione (lead_id, slot_id, data_lezione, stato, presente)
  VALUES (v_lb, v_slot, v_data, 'fatto', true) RETURNING id INTO v_ppl_fam;

  INSERT INTO prenotazioni_prima_lezione (lead_id, slot_id, data_lezione, stato, presente)
  VALUES (v_adu_lead, v_slot, v_data, 'fatto', true) RETURNING id INTO v_ppl_adu;
  IF v_min3_lead IS NOT NULL THEN
    INSERT INTO prenotazioni_prima_lezione (lead_id, slot_id, data_lezione, stato, presente)
    VALUES (v_min3_lead, v_slot, v_data, 'fatto', true) RETURNING id INTO v_ppl_min3;
  END IF;

  -- 1. adulto: tutto come oggi
  v_ctx := get_questionario_prima_context(v_ppl_adu);
  IF NOT (v_ctx->>'valida')::boolean OR (v_ctx->>'minore')::boolean OR v_ctx->>'fascia' IS NOT NULL
     OR v_ctx->>'nome_genitore' IS NOT NULL OR (v_ctx->>'gia_compilato')::boolean THEN
    RAISE EXCEPTION 'prova 1 FALLITA (contesto): %', v_ctx;
  END IF;
  v_out := salva_questionario_prima(v_ppl_adu, v_r_adulto, true, true);
  IF v_out IS DISTINCT FROM '{"ok": true, "proposta_accodata": true}'::jsonb THEN
    RAISE EXCEPTION 'prova 1 FALLITA (risposta): %', v_out;
  END IF;
  SELECT count(*) INTO v_n FROM eventi_notifica WHERE dedup_key = 'offerta.open:' || v_adu_user::text AND stato = 'da_mandare';
  IF v_n <> 1 THEN RAISE EXCEPTION 'prova 1 FALLITA: offerta.open non accodata'; END IF;
  SELECT * INTO e FROM eventi_notifica WHERE dedup_key = 'questionario.compilato.staff:' || v_ppl_adu;
  IF e.id IS NULL OR e.canale <> 'push' OR e.payload ? 'minore' OR e.payload ? 'telefono_genitore'
     OR NOT (e.payload->>'vuole_proposta')::boolean THEN
    RAISE EXCEPTION 'prova 1 FALLITA (avviso staff): %', row_to_json(e);
  END IF;
  RAISE NOTICE 'prova 1 OK: adulto come oggi, Open accodata, risposta %, chiavi avviso staff %', v_out,
    (SELECT array_agg(k ORDER BY k) FROM jsonb_object_keys(e.payload) k);

  -- 2. bambino, il genitore dice sì
  v_ctx := get_questionario_prima_context(v_ppl_bam);
  IF NOT (v_ctx->>'minore')::boolean OR v_ctx->>'fascia' IS DISTINCT FROM 'bambino'
     OR v_ctx->>'nome_genitore' IS DISTINCT FROM 'Provagenitore' OR v_ctx->>'nome' IS DISTINCT FROM 'Provabimbo' THEN
    RAISE EXCEPTION 'prova 2 FALLITA (contesto): %', v_ctx;
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_object_keys(v_ctx) k
              WHERE k NOT IN ('valida', 'nome', 'data_lezione', 'gia_compilato', 'minore', 'fascia', 'nome_genitore')) THEN
    RAISE EXCEPTION 'prova 2 FALLITA: il contesto (anon) ha chiavi in più: %', v_ctx;
  END IF;
  v_out := salva_questionario_prima(v_ppl_bam, v_r_gen, true, true);
  IF v_out IS DISTINCT FROM '{"ok": true, "proposta_accodata": false, "segreteria_avvisata": true}'::jsonb THEN
    RAISE EXCEPTION 'prova 2 FALLITA (risposta): %', v_out;
  END IF;
  IF EXISTS (SELECT 1 FROM eventi_notifica WHERE tipo_evento = 'offerta.open' AND payload->>'persona_id' = v_pers_bam::text) THEN
    RAISE EXCEPTION 'prova 2 FALLITA: offerta.open accodata per un minore';
  END IF;
  SELECT * INTO e FROM eventi_notifica WHERE dedup_key = 'questionario.compilato.staff:' || v_ppl_bam;
  IF e.id IS NULL OR e.canale <> 'both' OR NOT (e.payload->>'minore')::boolean
     OR e.payload->>'fascia' IS DISTINCT FROM 'bambino'
     OR e.payload->>'nome_genitore' IS DISTINCT FROM 'Provagenitore'
     OR e.payload->>'telefono_genitore' IS DISTINCT FROM '+39 000 0000001'
     OR e.payload->>'domande_genitore' IS DISTINCT FROM 'Possiamo fare a turni io e l''altro genitore?'
     OR NOT (e.payload->>'vuole_proposta')::boolean THEN
    RAISE EXCEPTION 'prova 2 FALLITA (avviso staff): %', row_to_json(e);
  END IF;
  IF (SELECT risposte->>'versione' FROM questionari_valorizzazione WHERE prenotazione_id = v_ppl_bam) IS DISTINCT FROM 'genitore' THEN
    RAISE EXCEPTION 'prova 2 FALLITA: risposte salvate senza versione genitore';
  END IF;
  RAISE NOTICE 'prova 2 OK: bambino con sì. Contesto %, risposta %, avviso staff %', v_ctx, v_out, e.payload;

  -- 3. minore vero con account proprio: nemmeno così parte la Open
  IF v_ppl_min3 IS NULL THEN
    RAISE NOTICE 'prova 3 saltata: nessun minore con account proprio';
  ELSE
    v_out := salva_questionario_prima(v_ppl_min3, v_r_gen, true, false);
    IF (v_out->>'proposta_accodata')::boolean OR NOT COALESCE((v_out->>'segreteria_avvisata')::boolean, false)
       OR EXISTS (SELECT 1 FROM eventi_notifica WHERE tipo_evento = 'offerta.open' AND payload->>'persona_id' = v_min3_persona::text
                     AND payload->>'origine' = 'questionario' AND created_at >= now()) THEN
      RAISE EXCEPTION 'prova 3 FALLITA: %', v_out;
    END IF;
    RAISE NOTICE 'prova 3 OK: minore con account, nessuna offerta.open, risposta %', v_out;
  END IF;

  -- 4. ragazzo, "non ora"
  v_ctx := get_questionario_prima_context(v_ppl_rag);
  IF NOT (v_ctx->>'minore')::boolean OR v_ctx->>'fascia' IS DISTINCT FROM 'ragazzo' THEN
    RAISE EXCEPTION 'prova 4 FALLITA (contesto): %', v_ctx;
  END IF;
  v_out := salva_questionario_prima(v_ppl_rag, v_r_gen, false, false);
  IF v_out IS DISTINCT FROM '{"ok": true, "proposta_accodata": false}'::jsonb THEN
    RAISE EXCEPTION 'prova 4 FALLITA (risposta): %', v_out;
  END IF;
  SELECT * INTO e FROM eventi_notifica WHERE dedup_key = 'questionario.compilato.staff:' || v_ppl_rag;
  IF e.id IS NULL OR (e.payload->>'vuole_proposta')::boolean OR e.payload->>'fascia' IS DISTINCT FROM 'ragazzo'
     OR EXISTS (SELECT 1 FROM eventi_notifica WHERE tipo_evento = 'offerta.open' AND payload->>'persona_id' = v_pers_rag::text) THEN
    RAISE EXCEPTION 'prova 4 FALLITA (avviso staff): %', row_to_json(e);
  END IF;
  RAISE NOTICE 'prova 4 OK: ragazzo con "non ora". Contesto %, risposta %', v_ctx, v_out;

  -- 5. genitore chiamato "Famiglia"
  v_ctx := get_questionario_prima_context(v_ppl_fam);
  IF NOT (v_ctx->>'minore')::boolean OR v_ctx ? 'nome_genitore' AND v_ctx->>'nome_genitore' IS NOT NULL THEN
    RAISE EXCEPTION 'prova 5 FALLITA (contesto): %', v_ctx;
  END IF;
  v_out := salva_questionario_prima(v_ppl_fam, v_r_gen, true, false);
  SELECT * INTO e FROM eventi_notifica WHERE dedup_key = 'questionario.compilato.staff:' || v_ppl_fam;
  IF e.payload->>'nome_genitore' IS NOT NULL OR e.payload->>'telefono_genitore' IS DISTINCT FROM '+39 000 0000003' THEN
    RAISE EXCEPTION 'prova 5 FALLITA (avviso staff): %', row_to_json(e);
  END IF;
  RAISE NOTICE 'prova 5 OK: "Famiglia" → nome_genitore NULL (la pagina dice "Ciao,"). Contesto %', v_ctx;

  -- 6. secondo invio del caso 2
  SELECT count(*) INTO v_n FROM eventi_notifica WHERE payload->>'persona_id' = v_pers_bam::text;
  v_out := salva_questionario_prima(v_ppl_bam, v_r_gen, true, true);
  IF v_out IS DISTINCT FROM '{"ok": false, "errore": "gia_compilato"}'::jsonb
     OR NOT (get_questionario_prima_context(v_ppl_bam)->>'gia_compilato')::boolean
     OR (SELECT count(*) FROM eventi_notifica WHERE payload->>'persona_id' = v_pers_bam::text) <> v_n THEN
    RAISE EXCEPTION 'prova 6 FALLITA: %', v_out;
  END IF;
  RAISE NOTICE 'prova 6 OK: secondo invio → %, nessun evento in più', v_out;

  RAISE NOTICE 'TUTTE LE PROVE OK (ROLLBACK in arrivo: niente resta nel DB)';
END $p$;

ROLLBACK;
