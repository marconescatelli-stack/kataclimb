-- ════════════════════════════════════════════════════════════════════════════════════
-- sql/sentito/02_prova.sql   (21 dic 2026)
-- PROVA di 01 con dati finti. Si lancia DOPO 01 applicato (con COMMIT) e finisce con ROLLBACK: niente resta nel
-- DB, gli eventi accodati qui non escono mai (il Worker vede solo i commit) e la sveglia net.http_post torna
-- indietro anche lei. Nessun indirizzo vero riceve niente. I salvataggi si fanno col ruolo anon, come la pagina.
--
-- Casi:
--   1. adulto con tre voci e parole: riga salvata, evento accodato con le frasi intere;
--   2. secondo invio nello stesso giorno: una riga sola, aggiornata, nessun evento in più;
--   3. il giorno dopo: riga nuova (la serie nel tempo);
--   4. solo "Niente di particolare": salvata; insieme ad altre voci "niente" cade;
--   5. nessuna voce e nessuna parola (o solo spazi): niente salvato;
--   6. chiave inventata: scartata, le altre restano; solo inventata: niente salvato;
--   7. parole oltre 500 caratteri: tagliate a 500;
--   8. Prima Lezione di 15 giorni fa, non fatta (prenotato), o persona inesistente: rifiutato;
--   9. bambino (figlio di un genitore) e ragazzo per fascia: rifiutati;
--  10. fascicolo: lo staff legge "sentito" con le frasi intere, un allievo sul proprio profilo no.
-- ════════════════════════════════════════════════════════════════════════════════════
BEGIN;

-- salva col ruolo anon, come fa la pagina
CREATE FUNCTION pg_temp.salva_anon(p uuid, v text[], t text) RETURNS jsonb LANGUAGE plpgsql AS $f$
DECLARE r jsonb;
BEGIN
  PERFORM set_config('role', 'anon', true);
  r := public.salva_sentito_prima(p, v, t);
  PERFORM set_config('role', 'none', true);
  RETURN r;
END $f$;

-- persona finta + lead + Prima Lezione
CREATE FUNCTION pg_temp.finta(p_nome text, p_fascia text, p_slot uuid, p_data date, p_stato text) RETURNS uuid LANGUAGE plpgsql AS $f$
DECLARE v_p uuid; v_l uuid;
BEGIN
  INSERT INTO persone (nome, cognome) VALUES (p_nome, 'Finto') RETURNING id INTO v_p;
  INSERT INTO lead_data (persona_id, fascia) VALUES (v_p, p_fascia) RETURNING id INTO v_l;
  INSERT INTO prenotazioni_prima_lezione (lead_id, slot_id, data_lezione, stato, presente)
  VALUES (v_l, p_slot, p_data, p_stato, CASE WHEN p_stato = 'fatto' THEN true END);
  RETURN v_p;
END $f$;

DO $p$
DECLARE
  v_oggi date := (now() AT TIME ZONE 'Europe/Rome')::date;
  v_slot uuid; v_data date; v_slot2 uuid; v_data2 date; v_slot_v uuid; v_data_v date;
  v_ok jsonb := '{"ok": true}'; v_no jsonb := '{"ok": false}';
  v_a uuid; v_b uuid; v_c uuid; v_vecchia uuid; v_pren uuid; v_bimbo uuid; v_ragazzo uuid; v_gen uuid; v_lg uuid;
  v_out jsonb; v_n int; r record; e record; v_staff uuid; v_all_user uuid; v_all_persona uuid;
BEGIN
  -- due orari liberi di Prima Lezione Adulti negli ultimi 14 giorni, uno di 15–40 giorni fa
  SELECT cas.id, d::date INTO v_slot, v_data
    FROM corsi_attivi_settimanali cas CROSS JOIN generate_series(v_oggi - 14, v_oggi - 1, interval '1 day') d
   WHERE cas.tipo_corso = 'prima_lezione' AND cas.fascia = 'adulti' AND cas.status = 'attivo' AND COALESCE(cas.capienza_max, 6) >= 4
     AND NOT EXISTS (SELECT 1 FROM giorni_chiusi g WHERE g.data = d::date)
     AND NOT EXISTS (SELECT 1 FROM slot_chiusure sc WHERE sc.slot_id = cas.id AND sc.data = d::date)
     AND NOT EXISTS (SELECT 1 FROM prenotazioni_prima_lezione x WHERE x.slot_id = cas.id AND x.data_lezione = d::date)
   ORDER BY d DESC, cas.id LIMIT 1;
  SELECT cas.id, d::date INTO v_slot2, v_data2
    FROM corsi_attivi_settimanali cas CROSS JOIN generate_series(v_oggi - 14, v_oggi - 1, interval '1 day') d
   WHERE cas.tipo_corso = 'prima_lezione' AND cas.fascia = 'adulti' AND cas.status = 'attivo' AND COALESCE(cas.capienza_max, 6) >= 4
     AND (cas.id, d::date) IS DISTINCT FROM (v_slot, v_data)
     AND NOT EXISTS (SELECT 1 FROM giorni_chiusi g WHERE g.data = d::date)
     AND NOT EXISTS (SELECT 1 FROM slot_chiusure sc WHERE sc.slot_id = cas.id AND sc.data = d::date)
     AND NOT EXISTS (SELECT 1 FROM prenotazioni_prima_lezione x WHERE x.slot_id = cas.id AND x.data_lezione = d::date)
   ORDER BY d DESC, cas.id LIMIT 1;
  SELECT cas.id, d::date INTO v_slot_v, v_data_v
    FROM corsi_attivi_settimanali cas CROSS JOIN generate_series(v_oggi - 40, v_oggi - 15, interval '1 day') d
   WHERE cas.tipo_corso = 'prima_lezione' AND cas.fascia = 'adulti' AND cas.status = 'attivo'
     AND NOT EXISTS (SELECT 1 FROM giorni_chiusi g WHERE g.data = d::date)
     AND NOT EXISTS (SELECT 1 FROM slot_chiusure sc WHERE sc.slot_id = cas.id AND sc.data = d::date)
     AND NOT EXISTS (SELECT 1 FROM prenotazioni_prima_lezione x WHERE x.slot_id = cas.id AND x.data_lezione = d::date)
   ORDER BY d DESC, cas.id LIMIT 1;
  IF v_slot IS NULL OR v_slot2 IS NULL OR v_slot_v IS NULL THEN RAISE EXCEPTION 'prova: orari liberi non trovati'; END IF;

  v_a       := pg_temp.finta('Provauno',    'adulto',  v_slot,   v_data,   'fatto');
  v_b       := pg_temp.finta('Provadue',    NULL,      v_slot,   v_data,   'fatto');
  v_c       := pg_temp.finta('Provatre',    'adulto',  v_slot,   v_data,   'fatto');
  v_pren    := pg_temp.finta('Provaquattro','adulto',  v_slot,   v_data,   'prenotato');
  v_bimbo   := pg_temp.finta('Provabimbo',  NULL,      v_slot2,  v_data2,  'fatto');
  v_ragazzo := pg_temp.finta('Provaragazzo','ragazzo', v_slot2,  v_data2,  'fatto');
  v_vecchia := pg_temp.finta('Provavecchia','adulto',  v_slot_v, v_data_v, 'fatto');
  INSERT INTO persone (nome, cognome) VALUES ('Provagenitore', 'Finto') RETURNING id INTO v_gen;
  INSERT INTO lead_data (persona_id, fascia) VALUES (v_gen, 'adulto') RETURNING id INTO v_lg;
  INSERT INTO crm_relazioni (lead_genitore_id, lead_figlio_id, tipo_relazione, pagante)
  SELECT v_lg, ld.id, 'genitore_figlio', true FROM lead_data ld WHERE ld.persona_id = v_bimbo;

  -- 1
  v_out := pg_temp.salva_anon(v_a, ARRAY['sorriso','teso','corpo'], '  Mi tremavano le mani.  ');
  SELECT * INTO r FROM sentito_lezione WHERE persona_id = v_a;
  IF v_out IS DISTINCT FROM v_ok OR r.voci IS DISTINCT FROM ARRAY['teso','corpo','sorriso'] OR r.parole IS DISTINCT FROM 'Mi tremavano le mani.'
     OR r.versione_testi <> 1 OR r.tappa <> 'prima_lezione' OR r.origine <> 'qr' OR r.prenotazione_id IS NULL THEN
    RAISE EXCEPTION 'prova 1 FALLITA: % %', v_out, row_to_json(r);
  END IF;
  SELECT * INTO e FROM eventi_notifica WHERE dedup_key = 'sentito.prima.staff:' || r.id;
  IF e.id IS NULL OR e.canale <> 'email' OR e.user_id IS NOT NULL OR e.stato <> 'da_mandare'
     OR jsonb_array_length(e.payload->'frasi') <> 3 OR e.payload->'frasi'->>0 <> 'Non mi aspettavo di sentirmi così teso/a.'
     OR e.payload->>'parole' <> 'Mi tremavano le mani.' OR e.payload->>'data' <> v_data::text OR e.payload->>'lead_id' IS NULL THEN
    RAISE EXCEPTION 'prova 1 FALLITA (evento): %', row_to_json(e);
  END IF;
  RAISE NOTICE 'prova 1 OK: tre voci e parole. Evento: %', e.payload;

  -- 2
  v_out := pg_temp.salva_anon(v_a, ARRAY['fidato'], NULL);
  SELECT count(*) INTO v_n FROM sentito_lezione WHERE persona_id = v_a;
  SELECT * INTO r FROM sentito_lezione WHERE persona_id = v_a;
  IF v_out IS DISTINCT FROM v_ok OR v_n <> 1 OR r.voci IS DISTINCT FROM ARRAY['fidato'] OR r.parole IS NOT NULL
     OR (SELECT count(*) FROM eventi_notifica WHERE tipo_evento = 'sentito.prima.staff' AND payload->>'persona_id' = v_a::text) <> 1 THEN
    RAISE EXCEPTION 'prova 2 FALLITA: % righe, %', v_n, row_to_json(r);
  END IF;
  RAISE NOTICE 'prova 2 OK: secondo invio nello stesso giorno, una riga sola aggiornata, un evento solo';

  -- 3
  UPDATE sentito_lezione SET created_at = created_at - interval '1 day' WHERE persona_id = v_a;
  v_out := pg_temp.salva_anon(v_a, ARRAY['forte'], NULL);
  SELECT count(*) INTO v_n FROM sentito_lezione WHERE persona_id = v_a;
  IF v_out IS DISTINCT FROM v_ok OR v_n <> 2 THEN RAISE EXCEPTION 'prova 3 FALLITA: % righe', v_n; END IF;
  RAISE NOTICE 'prova 3 OK: il giorno dopo si aggiunge una riga';

  -- 4
  v_out := pg_temp.salva_anon(v_b, ARRAY['niente'], '');
  SELECT * INTO r FROM sentito_lezione WHERE persona_id = v_b;
  IF v_out IS DISTINCT FROM v_ok OR r.voci IS DISTINCT FROM ARRAY['niente'] THEN RAISE EXCEPTION 'prova 4 FALLITA: %', row_to_json(r); END IF;
  v_out := pg_temp.salva_anon(v_b, ARRAY['niente','disagio'], NULL);
  SELECT * INTO r FROM sentito_lezione WHERE persona_id = v_b;
  IF r.voci IS DISTINCT FROM ARRAY['disagio'] THEN RAISE EXCEPTION 'prova 4 FALLITA (niente con altre): %', row_to_json(r); END IF;
  RAISE NOTICE 'prova 4 OK: solo "Niente di particolare" salvata; con altre voci cade';

  -- 5 e 6 (persona c: ancora nessuna riga)
  IF pg_temp.salva_anon(v_c, '{}', '   ') IS DISTINCT FROM v_no OR pg_temp.salva_anon(v_c, NULL, NULL) IS DISTINCT FROM v_no
     OR EXISTS (SELECT 1 FROM sentito_lezione WHERE persona_id = v_c) THEN
    RAISE EXCEPTION 'prova 5 FALLITA';
  END IF;
  RAISE NOTICE 'prova 5 OK: nessuna voce e nessuna parola, niente salvato';
  IF pg_temp.salva_anon(v_c, ARRAY['inventata'], NULL) IS DISTINCT FROM v_no
     OR EXISTS (SELECT 1 FROM sentito_lezione WHERE persona_id = v_c) THEN
    RAISE EXCEPTION 'prova 6 FALLITA (solo inventata)';
  END IF;
  v_out := pg_temp.salva_anon(v_c, ARRAY['inventata','vergogna','vergogna', NULL], NULL);
  SELECT * INTO r FROM sentito_lezione WHERE persona_id = v_c;
  IF v_out IS DISTINCT FROM v_ok OR r.voci IS DISTINCT FROM ARRAY['vergogna'] THEN RAISE EXCEPTION 'prova 6 FALLITA: %', row_to_json(r); END IF;
  RAISE NOTICE 'prova 6 OK: chiave inventata scartata';

  -- 7
  v_out := pg_temp.salva_anon(v_c, NULL, repeat('à', 900));
  SELECT * INTO r FROM sentito_lezione WHERE persona_id = v_c;
  IF v_out IS DISTINCT FROM v_ok OR length(r.parole) <> 500 OR cardinality(r.voci) <> 0 THEN RAISE EXCEPTION 'prova 7 FALLITA'; END IF;
  RAISE NOTICE 'prova 7 OK: parole tagliate a 500 caratteri';

  -- 8 e 9
  IF pg_temp.salva_anon(v_vecchia, ARRAY['teso'], NULL) IS DISTINCT FROM v_no
     OR pg_temp.salva_anon(v_pren, ARRAY['teso'], NULL) IS DISTINCT FROM v_no
     OR pg_temp.salva_anon(gen_random_uuid(), ARRAY['teso'], NULL) IS DISTINCT FROM v_no
     OR pg_temp.salva_anon(NULL, ARRAY['teso'], NULL) IS DISTINCT FROM v_no THEN
    RAISE EXCEPTION 'prova 8 FALLITA';
  END IF;
  RAISE NOTICE 'prova 8 OK: lezione vecchia, lezione non fatta e persona inesistente rifiutate';
  IF pg_temp.salva_anon(v_bimbo, ARRAY['teso'], NULL) IS DISTINCT FROM v_no
     OR pg_temp.salva_anon(v_ragazzo, ARRAY['teso'], NULL) IS DISTINCT FROM v_no
     OR EXISTS (SELECT 1 FROM sentito_lezione WHERE persona_id IN (v_vecchia, v_pren, v_bimbo, v_ragazzo)) THEN
    RAISE EXCEPTION 'prova 9 FALLITA';
  END IF;
  RAISE NOTICE 'prova 9 OK: bambino e ragazzo rifiutati';

  -- 10
  SELECT user_id INTO v_staff FROM profile_data WHERE role = 'creator' AND user_id IS NOT NULL LIMIT 1;
  PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', v_staff, 'role', 'authenticated')::text, true);
  v_out := get_questionari_persona(v_a);
  IF NOT (v_out->>'ok')::boolean OR jsonb_array_length(v_out->'sentito') <> 2
     OR v_out->'sentito'->0->'frasi'->>0 <> 'Mi sono sentito/a più forte di quanto credevo.' THEN
    RAISE EXCEPTION 'prova 10 FALLITA (staff): %', v_out;
  END IF;
  SELECT user_id, persona_id INTO v_all_user, v_all_persona FROM profile_data
   WHERE user_id IS NOT NULL AND persona_id IS NOT NULL AND COALESCE(role, '') NOT IN ('creator','segreteria','istruttore') LIMIT 1;
  PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', v_all_user, 'role', 'authenticated')::text, true);
  v_out := get_questionari_persona(v_all_persona);
  IF NOT (v_out->>'ok')::boolean OR v_out ? 'sentito' OR (get_questionari_persona(v_a)->>'ok')::boolean THEN
    RAISE EXCEPTION 'prova 10 FALLITA (allievo): legge quello che è dello staff';
  END IF;
  PERFORM set_config('request.jwt.claims', '', true);
  RAISE NOTICE 'prova 10 OK: lo staff legge le frasi intere, l''allievo non riceve "sentito"';

  RAISE NOTICE 'TUTTE LE PROVE OK (ROLLBACK in arrivo: niente resta nel DB)';
END $p$;

ROLLBACK;
