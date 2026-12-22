-- ════════════════════════════════════════════════════════════════════════════════════
-- sql/sentito/01_sentito_prima_lezione.sql   (Marco, 21 dic 2026)
-- "COSA HAI SENTITO" A FINE PRIMA LEZIONE ADULTI, PRIMA DELLA PROPOSTA OPEN
--
-- La pagina sentito-prima.html (senza login, dal QR dell'istruttore) salva le voci toccate e la riga libera.
--
-- a) tabella sentito_lezione: una riga per risposta, nel tempo più d'una per persona (nessun UNIQUE).
--    RLS attiva, nessuna policy per anon: si scrive solo dalla funzione, legge solo lo staff.
-- b) _sentito_frasi(voci, versione): dalle chiavi alle frasi intere, in un posto solo (mail e fascicolo).
--    Se un giorno una frase cambia si AGGIUNGE la versione 2 qui, la 1 resta.
-- c) salva_sentito_prima(persona, voci, parole), aperta ad anon. L'uuid nel link è la chiave, come in
--    salva_questionario_prima, ma scrive solo se la persona ha una Prima Lezione Adulti 'fatto' negli ultimi
--    14 giorni e non è un minore; altrimenti {"ok": false} senza dire perché. Non restituisce dati.
--    Una riga per persona al giorno (ora di Roma): il secondo invio aggiorna la riga e non rimanda la mail.
--    Accoda sentito.prima.staff (mail a Marco, Worker kataclimb-notifiche v3.16) e sveglia il Worker.
-- d) get_questionari_persona: al JSON si AGGIUNGE "sentito", solo se chi legge è dello staff (decisione Marco
--    21 dic: la persona non lo vede nel suo diario). Il resto della funzione resta VERBATIM.
--
-- NON LANCIARE da Claude Code. Finisce con ROLLBACK: per applicarlo togliere l'ultima riga e mettere COMMIT.
-- Ordine al "vai": PRIMA il Worker v3.16, POI questo SQL, POI la pagina.
-- Prova con dati finti: 02 (dopo questo, ROLLBACK).
-- ════════════════════════════════════════════════════════════════════════════════════
BEGIN;

-- a) ─────────────────────────────────────────────────────────────────────────────────
CREATE TABLE public.sentito_lezione (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  persona_id      uuid NOT NULL REFERENCES public.persone(id),
  prenotazione_id uuid REFERENCES public.prenotazioni_prima_lezione(id) ON DELETE SET NULL,
  tappa           text NOT NULL DEFAULT 'prima_lezione',
  voci            text[] NOT NULL DEFAULT '{}',
  parole          text CHECK (length(parole) <= 500),
  versione_testi  int NOT NULL DEFAULT 1,
  origine         text NOT NULL DEFAULT 'qr',
  created_at      timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX sentito_lezione_persona_idx ON public.sentito_lezione (persona_id, created_at DESC);

ALTER TABLE public.sentito_lezione ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.sentito_lezione FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.sentito_lezione TO authenticated;
-- stessa regola staff di _puo_leggere_questionari (senza il ramo "la persona stessa")
CREATE POLICY staff_read_sentito ON public.sentito_lezione FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.profile_data pd
                  WHERE pd.user_id = auth.uid() AND pd.role IN ('creator', 'segreteria', 'istruttore')));

COMMENT ON TABLE public.sentito_lezione IS
  'Cosa ha sentito la persona a fine lezione (sentito-prima.html, sql/sentito/01, 21/12/2026). Voci = chiavi stabili, frasi in _sentito_frasi. Non è una misura e non è un voto. Più righe per persona: è la serie che serve.';

-- b) ─────────────────────────────────────────────────────────────────────────────────
CREATE FUNCTION public._sentito_frasi(p_voci text[], p_versione int DEFAULT 1)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path TO 'public' AS $f$
  SELECT COALESCE(jsonb_agg(t.frase ORDER BY t.n), '[]'::jsonb)
    FROM (VALUES
      (1,  1, 'teso',       'Non mi aspettavo di sentirmi così teso/a.'),
      (1,  2, 'vergogna',   'Stranamente ho percepito vergogna.'),
      (1,  3, 'disagio',    'Ho percepito disagio.'),
      (1,  4, 'accelerato', 'Mi sono sentito/a accelerato/a.'),
      (1,  5, 'frenato',    'Mi sono sentito/a frenato/a.'),
      (1,  6, 'emozionato', 'Mi sono emozionato/a, non me l''aspettavo.'),
      (1,  7, 'corpo',      'Non immaginavo di poter avere questa relazione con il mio corpo e con il movimento.'),
      (1,  8, 'forte',      'Mi sono sentito/a più forte di quanto credevo.'),
      (1,  9, 'fidato',     'Mi sono fidato/a, e non me lo aspettavo.'),
      (1, 10, 'sorriso',    'Mi è venuto da sorridere.'),
      (1, 11, 'niente',     'Niente di particolare.')
    ) AS t(versione, n, chiave, frase)
   WHERE t.versione = p_versione AND t.chiave = ANY (p_voci);
$f$;
REVOKE ALL ON FUNCTION public._sentito_frasi(text[], int) FROM PUBLIC, anon, authenticated;

-- c) ─────────────────────────────────────────────────────────────────────────────────
CREATE FUNCTION public.salva_sentito_prima(p_persona_id uuid, p_voci text[], p_parole text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE
  v_oggi     date := (now() AT TIME ZONE 'Europe/Rome')::date;
  v_versione int  := 1;
  v_voci     text[];
  v_parole   text := NULLIF(btrim(left(btrim(COALESCE(p_parole, '')), 500)), '');
  v_ppl uuid; v_slot uuid; v_data date; v_lead uuid; v_nome text; v_cognome text;
  v_id uuid; v_ev uuid; v_istr text; v_url text; v_key text;
BEGIN
  -- solo le undici chiavi, senza doppioni e nell'ordine della pagina; "niente" vale solo da sola
  SELECT COALESCE(array_agg(k ORDER BY n), '{}') INTO v_voci
    FROM unnest(ARRAY['teso','vergogna','disagio','accelerato','frenato','emozionato',
                      'corpo','forte','fidato','sorriso','niente']) WITH ORDINALITY AS t(k, n)
   WHERE k = ANY (COALESCE(p_voci, '{}'));
  IF cardinality(v_voci) > 1 THEN v_voci := array_remove(v_voci, 'niente'); END IF;
  IF cardinality(v_voci) = 0 AND v_parole IS NULL THEN
    RETURN jsonb_build_object('ok', false);
  END IF;

  -- Prima Lezione Adulti fatta negli ultimi 14 giorni (la finestra del bottone "Proposta Open"), mai un minore
  SELECT ppl.id, ppl.slot_id, ppl.data_lezione, ld.id, pe.nome, pe.cognome
    INTO v_ppl, v_slot, v_data, v_lead, v_nome, v_cognome
    FROM prenotazioni_prima_lezione ppl
    JOIN lead_data ld ON ld.id = ppl.lead_id
    JOIN persone pe   ON pe.id = ld.persona_id
    JOIN corsi_attivi_settimanali cas ON cas.id = ppl.slot_id
   WHERE ld.persona_id = p_persona_id
     AND ppl.stato = 'fatto' AND ppl.tipo_prenotazione IS NULL
     AND cas.tipo_corso = 'prima_lezione' AND cas.fascia = 'adulti'
     AND ppl.data_lezione BETWEEN v_oggi - 14 AND v_oggi
     AND COALESCE(ld.fascia, 'adulto') NOT IN ('bambino', 'ragazzo')
     AND NOT COALESCE((SELECT s.via_genitore FROM _scarpette_destinatario(p_persona_id) s), false)
   ORDER BY ppl.data_lezione DESC, ppl.created_at DESC
   LIMIT 1;
  IF v_ppl IS NULL THEN
    RETURN jsonb_build_object('ok', false);
  END IF;

  -- una riga per persona al giorno, anche con due tocchi insieme
  PERFORM pg_advisory_xact_lock(hashtextextended('sentito_lezione:' || p_persona_id, 0));
  SELECT id INTO v_id FROM sentito_lezione
   WHERE persona_id = p_persona_id AND tappa = 'prima_lezione'
     AND (created_at AT TIME ZONE 'Europe/Rome')::date = v_oggi
   ORDER BY created_at DESC LIMIT 1;
  IF v_id IS NOT NULL THEN
    UPDATE sentito_lezione
       SET voci = v_voci, parole = v_parole, versione_testi = v_versione, prenotazione_id = v_ppl
     WHERE id = v_id;
  ELSE
    INSERT INTO sentito_lezione (persona_id, prenotazione_id, voci, parole, versione_testi)
    VALUES (p_persona_id, v_ppl, v_voci, v_parole, v_versione)
    RETURNING id INTO v_id;
  END IF;

  -- avviso a Marco: mail dal Worker v3.16. Un errore qui non fa fallire il salvataggio.
  BEGIN
    SELECT regexp_replace(string_agg(NULLIF(trim(pr.nome), ''), ', ' ORDER BY pr.nome), ', ([^,]*)$', ' e \1')
      INTO v_istr
      FROM profiles pr WHERE pr.user_id IN (SELECT _istruttori_della_lezione(v_slot, v_data));

    v_ev := registra_evento_notifica('sentito.prima.staff', NULL, 'email',
      jsonb_build_object('sentito_id', v_id, 'persona_id', p_persona_id, 'lead_id', v_lead,
                         'nome', v_nome, 'cognome', v_cognome, 'data', v_data, 'istruttore', v_istr,
                         'frasi', _sentito_frasi(v_voci, v_versione), 'parole', v_parole),
      now(), 'sentito.prima.staff:' || v_id);

    IF v_ev IS NOT NULL THEN  -- NULL = secondo invio del giorno: la mail è già partita
      SELECT decrypted_secret INTO v_url FROM vault.decrypted_secrets WHERE name = 'notifiche_worker_url';
      SELECT decrypted_secret INTO v_key FROM vault.decrypted_secrets WHERE name = 'service_role_key';
      IF v_url IS NOT NULL AND v_key IS NOT NULL THEN
        BEGIN
          PERFORM net.http_post(
            url     := v_url || '/run',
            headers := jsonb_build_object('Authorization', 'Bearer ' || v_key, 'Content-Type', 'application/json'),
            body    := '{}'::jsonb);
        EXCEPTION WHEN OTHERS THEN
          NULL;  -- l'evento resta in coda: lo prende il giro successivo del Worker
        END;
      END IF;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    RAISE WARNING 'sentito.prima.staff non accodato: %', SQLERRM;
  END;

  RETURN jsonb_build_object('ok', true);
END $f$;
REVOKE ALL ON FUNCTION public.salva_sentito_prima(uuid, text[], text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.salva_sentito_prima(uuid, text[], text) TO anon, authenticated;
COMMENT ON FUNCTION public.salva_sentito_prima(uuid, text[], text) IS
  'Pagina sentito-prima.html (anon), sql/sentito/01. Scrive solo con una Prima Lezione Adulti fatta negli ultimi 14 giorni, mai minori. Una riga per persona al giorno. Risponde solo ok.';

-- d) ─────────────────────────────────────────────────────────────────────────────────
-- Sostituzione a frammento esatto sul corpo live (letto il 21/12/2026): se il corpo è cambiato si ferma tutto.
DO $p$
DECLARE
  v_def text := pg_get_functiondef('public.get_questionari_persona(uuid)'::regprocedure);
  v_da  text := $a$  RETURN jsonb_build_object('ok', true, 'questionari', v);$a$;
  v_a   text := $a$  -- sql/sentito/01 (21 dic 2026): cosa ha sentito a fine lezione, solo per lo staff
  RETURN jsonb_build_object('ok', true, 'questionari', v)
      || CASE WHEN EXISTS (SELECT 1 FROM profile_data pd
                            WHERE pd.user_id = auth.uid() AND pd.role IN ('creator','segreteria','istruttore'))
              THEN jsonb_build_object('sentito', (
                     SELECT COALESCE(jsonb_agg(jsonb_build_object(
                              'id',           sl.id,
                              'tappa',        sl.tappa,
                              'data_lezione', ppl.data_lezione,
                              'scritto_at',   sl.created_at,
                              'frasi',        _sentito_frasi(sl.voci, sl.versione_testi),
                              'parole',       sl.parole
                            ) ORDER BY sl.created_at DESC), '[]'::jsonb)
                       FROM sentito_lezione sl
                       LEFT JOIN prenotazioni_prima_lezione ppl ON ppl.id = sl.prenotazione_id
                      WHERE sl.persona_id = p_persona_id))
              ELSE '{}'::jsonb END;$a$;
  v_n int := (length(v_def) - length(replace(v_def, v_da, ''))) / length(v_da);
BEGIN
  IF v_n <> 1 THEN
    RAISE EXCEPTION '01: get_questionari_persona è cambiata (frammento trovato % volte, atteso 1)', v_n;
  END IF;
  EXECUTE replace(v_def, v_da, v_a);
END $p$;

-- controlli ──────────────────────────────────────────────────────────────────────────
DO $c$
BEGIN
  IF NOT has_function_privilege('anon', 'public.salva_sentito_prima(uuid, text[], text)', 'EXECUTE') THEN
    RAISE EXCEPTION '01: anon non può chiamare salva_sentito_prima';
  END IF;
  IF has_function_privilege('anon', 'public._sentito_frasi(text[], int)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.get_questionari_persona(uuid)', 'EXECUTE')
     OR has_table_privilege('anon', 'public.sentito_lezione', 'SELECT, INSERT, UPDATE, DELETE')
     OR has_table_privilege('authenticated', 'public.sentito_lezione', 'INSERT, UPDATE, DELETE') THEN
    RAISE EXCEPTION '01: permessi troppo larghi';
  END IF;
  IF jsonb_array_length(_sentito_frasi(ARRAY['teso','vergogna','disagio','accelerato','frenato','emozionato',
       'corpo','forte','fidato','sorriso','niente'], 1)) <> 11 THEN
    RAISE EXCEPTION '01: le frasi non sono undici';
  END IF;
  RAISE NOTICE '01 OK: tabella, salvataggio aperto ad anon, fascicolo con "sentito" solo per lo staff';
END $c$;

ROLLBACK;
