-- ════════════════════════════════════════════════════════════════════════════
-- LEZIONE SINGOLA GENITORI · v1 · 2026-12-15 (decisioni Marco 15 dic 2026)
--
-- Una lezione singola a 20 € dentro il Corso Genitori KataClimb, per il genitore
-- che ha GIÀ fatto la Prima Lezione Genitori. NON è una Prima Lezione.
-- Pagina riservata lezione-singola-genitori.html, stripe-worker v3.110.
--
-- La prenotazione sta in prenotazioni_prima_lezione, sullo slot del Corso Genitori
-- (tipo_corso 'genitori'), ancorata al genitore, con
--   tipo_prenotazione = 'lezione_singola_genitori'.
-- Le funzioni già corrette l'11 dic con "tipo_prenotazione IS NULL" (conteggi,
-- rendiconto, funnel, prima_paid, prima_done, promemoria, questionario) la saltano
-- già: qui NON si toccano.
--
-- Cosa fa questo file:
--   1. vincolo: il nuovo valore di tipo_prenotazione
--   2. capienza del Corso Genitori: 10 posti (capienza_max). Gli slot
--      prima_lezione_genitori NON si toccano.
--      Nota: la stessa capienza_max vale anche per gli abbonamenti al Corso Genitori.
--   3. posti occupati = abbonati attivi dello slot + Prime Lezioni Genitori nella
--      stessa ora + Lezioni Singole Genitori
--   4. sposta_prima_lezione: solo su un'altra lezione del Corso Genitori, con quei posti
--   5. avviso all'istruttore (mail + push che partono già dal DB): nome giusto della
--      lezione, sempre spedito anche quando l'impegno di quel giorno è ritirato, e
--      nell'elenco "Chi c'è" anche gli abbonati e le Prime Lezioni Genitori di quell'ora
--   6. compensi: la Lezione Singola Genitori fatta vale come presenza, sia nella
--      lezione (v_compenso_lezioni) sia nel turno di Sala con Monitor
--      (v_compenso_turni_monitor). Solo righe nuove: nessun compenso passato cambia.
--   7. niente mail Offerta Open per una lezione singola (cron_accoda_offerta_open)
--   8. scheda, cronologia e diario: non la chiamano "Prima Lezione"
--
-- NON c'è qui: l'attivazione della lezione del giovedì 18–19 al primo prenotato
-- (impegno dell'istruttore) e la mail al genitore quando la lezione si sposta:
-- sono nel file 02_giovedi18_e_mail_spostamento_2026-12-15.sql.
--
-- Ogni sostituzione controlla che il frammento compaia esattamente il numero di
-- volte atteso: se il testo live è cambiato, l'intero file si ferma e non scrive nulla.
--
-- ⚠️ Finisce con ROLLBACK: per applicarlo davvero sostituire l'ultima riga con COMMIT.
-- ⚠️ Prima il SQL, poi il Worker v3.110, poi le pagine.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

-- ── 1. vincolo ───────────────────────────────────────────────────────────────
ALTER TABLE public.prenotazioni_prima_lezione
  DROP CONSTRAINT IF EXISTS prenotazioni_prima_lezione_tipo_prenotazione_check;
ALTER TABLE public.prenotazioni_prima_lezione
  ADD CONSTRAINT prenotazioni_prima_lezione_tipo_prenotazione_check
  CHECK (tipo_prenotazione IS NULL OR tipo_prenotazione IN ('lezione_singola_gruppo', 'lezione_singola_genitori'));

COMMENT ON COLUMN public.prenotazioni_prima_lezione.tipo_prenotazione IS
  'NULL = Prima Lezione / Lezione Privata Bambini / scuole (come prima). '
  '''lezione_singola_gruppo'' = Lezione Singola di Gruppo nel Corso Bambini (stripe-worker v3.108, 11 dic 2026). '
  '''lezione_singola_genitori'' = Lezione Singola Genitori nel Corso Genitori (stripe-worker v3.110, 15 dic 2026). '
  'Le due lezioni singole non sono Prime Lezioni: fuori da conteggi, funnel e mail delle Prime Lezioni.';

-- ── 2. capienza del Corso Genitori: 10 posti per ora (Marco 15 dic) ──────────
UPDATE public.corsi_attivi_settimanali
   SET capienza_max = 10
 WHERE tipo_corso = 'genitori' AND capienza_max IS DISTINCT FROM 10;

-- ── 3. posti occupati ────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.lezione_singola_genitori_occupati(p_slot_id uuid, p_data date, p_escludi uuid[] DEFAULT '{}'::uuid[])
RETURNS integer
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $function$
  -- Abbonati: contano finché l'iscrizione è attiva, anche se quel giorno sono assenti e anche
  -- se il mese pagato finisce prima (si rinnova di mese in mese: il posto resta loro).
  SELECT (
    (SELECT count(*) FROM iscrizioni_minori_slot x
       JOIN iscrizioni_minori im ON im.id = x.iscrizione_id
      WHERE x.slot_id = p_slot_id AND im.status = 'attiva'
        AND (im.data_inizio IS NULL OR im.data_inizio <= p_data))
    +
    (SELECT count(*) FROM corsi_attivi_settimanali c
       JOIN corsi_attivi_settimanali cp ON cp.tipo_corso = 'prima_lezione_genitori'
        AND cp.ora_inizio < c.ora_fine AND cp.ora_fine > c.ora_inizio
       JOIN prenotazioni_prima_lezione p ON p.slot_id = cp.id
      WHERE c.id = p_slot_id AND p.data_lezione = p_data AND p.tipo_prenotazione IS NULL
        AND p.stato IN ('prenotato','fatto','no_show','in_attesa_pagamento'))
    +
    (SELECT count(*) FROM prenotazioni_prima_lezione p
      WHERE p.slot_id = p_slot_id AND p.data_lezione = p_data
        AND p.tipo_prenotazione = 'lezione_singola_genitori'
        AND p.stato IN ('prenotato','fatto','no_show','in_attesa_pagamento')
        AND NOT (p.id = ANY(p_escludi)))
  )::int;
$function$;

COMMENT ON FUNCTION public.lezione_singola_genitori_occupati(uuid, date, uuid[]) IS
  'Posti occupati in una lezione del Corso Genitori (15 dic 2026): abbonati attivi + Prime Lezioni Genitori nella stessa ora + Lezioni Singole Genitori.';

REVOKE ALL ON FUNCTION public.lezione_singola_genitori_occupati(uuid, date, uuid[]) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.lezione_singola_genitori_occupati(uuid, date, uuid[]) TO service_role;

CREATE OR REPLACE FUNCTION public.conteggi_lezione_singola_genitori(p_dal date, p_al date)
RETURNS TABLE(slot_id uuid, data_lezione date, occupati integer, posti integer)
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $function$
  -- Una riga per ogni lezione del Corso Genitori nella finestra (massimo 62 giorni).
  -- Solo numeri, nessun dato di persone. posti NULL = nessun limite.
  SELECT c.id, g.d::date, lezione_singola_genitori_occupati(c.id, g.d::date), c.capienza_max
  FROM generate_series(p_dal, LEAST(p_al, p_dal + 62), interval '1 day') AS g(d)
  JOIN corsi_attivi_settimanali c
    ON c.giorno_settimana = extract(isodow FROM g.d)
  WHERE c.tipo_corso = 'genitori' AND c.status = 'attivo' AND c.data_evento IS NULL;
$function$;

COMMENT ON FUNCTION public.conteggi_lezione_singola_genitori(date, date) IS
  'Lezione Singola Genitori (15 dic 2026): posti occupati e capienza per lezione del Corso Genitori. La leggono Worker, pagina riservata e agenda.';

REVOKE ALL ON FUNCTION public.conteggi_lezione_singola_genitori(date, date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.conteggi_lezione_singola_genitori(date, date) TO anon, authenticated, service_role;

-- ── strumenti temporanei: sostituiscono frammenti esatti nel testo live ──────
CREATE FUNCTION pg_temp.lsge_testo(p_cosa text, d text, p_da text[], p_a text[], p_attese int[])
RETURNS text
LANGUAGE plpgsql
AS $patch$
DECLARE
  n int;
BEGIN
  FOR i IN 1 .. array_length(p_da, 1) LOOP
    n := (length(d) - length(replace(d, p_da[i], ''))) / length(p_da[i]);
    IF n IS DISTINCT FROM p_attese[i] THEN
      RAISE EXCEPTION 'Lezione Singola Genitori: in % il frammento % compare % volte invece di %: testo live cambiato, mi fermo',
        p_cosa, i, n, p_attese[i];
    END IF;
    d := replace(d, p_da[i], p_a[i]);
  END LOOP;
  RETURN d;
END
$patch$;

CREATE FUNCTION pg_temp.lsge_fn(p_fn regprocedure, p_da text[], p_a text[], p_attese int[])
RETURNS void
LANGUAGE plpgsql
AS $patch$
BEGIN
  EXECUTE pg_temp.lsge_testo(p_fn::text, pg_get_functiondef(p_fn), p_da, p_a, p_attese);
END
$patch$;

-- CREATE OR REPLACE VIEW tiene proprietario e permessi; le opzioni (security_invoker) si ripassano
CREATE FUNCTION pg_temp.lsge_vista(p_vista regclass, p_da text[], p_a text[], p_attese int[])
RETURNS void
LANGUAGE plpgsql
AS $patch$
DECLARE
  v_opz text;
BEGIN
  SELECT CASE WHEN reloptions IS NULL THEN '' ELSE ' WITH (' || array_to_string(reloptions, ', ') || ')' END
    INTO v_opz FROM pg_class WHERE oid = p_vista;
  EXECUTE 'CREATE OR REPLACE VIEW public.' || quote_ident((SELECT relname FROM pg_class WHERE oid = p_vista)) || v_opz || ' AS '
    || pg_temp.lsge_testo(p_vista::text, pg_get_viewdef(p_vista), p_da, p_a, p_attese);
END
$patch$;

-- ── 4. spostare una Lezione Singola Genitori ─────────────────────────────────
SELECT pg_temp.lsge_fn('public.sposta_prima_lezione(uuid,uuid,date,boolean)'::regprocedure,
  ARRAY[
    '  ELSIF v_new_slot.tipo_corso NOT LIKE ''prima_lezione%'' THEN',
    '    IF v_occupati + v_n > v_cap THEN'
  ],
  ARRAY[
    E'  ELSIF v_p.tipo_prenotazione = ''lezione_singola_genitori'' THEN\n    -- Lezione Singola Genitori (15 dic 2026): solo su un''altra lezione del Corso Genitori\n    IF v_new_slot.tipo_corso <> ''genitori'' THEN\n      RAISE EXCEPTION ''La Lezione Singola Genitori si sposta solo su una lezione del Corso Genitori'';\n    END IF;\n  ELSIF v_new_slot.tipo_corso NOT LIKE ''prima_lezione%'' THEN',
    E'    IF v_p.tipo_prenotazione = ''lezione_singola_genitori'' THEN  -- anche abbonati e Prime Lezioni Genitori di quell''ora\n      v_occupati := lezione_singola_genitori_occupati(p_nuovo_slot_id, p_nuova_data, v_ids);\n    END IF;\n    IF v_occupati + v_n > v_cap THEN'
  ],
  ARRAY[1,1]);

-- ── 5. avviso all'istruttore ─────────────────────────────────────────────────
SELECT pg_temp.lsge_fn('public.tg_avviso_prenotazione_istruttore()'::regprocedure,
  ARRAY[
    'CROSS JOIN LATERAL _istruttori_della_lezione(l.slot_id, l.data) u',
    '_nome_lezione_completo(COALESCE(r.tipo_corso, r.tipo_old), v_fascia_p)'
  ],
  ARRAY[
    E'CROSS JOIN LATERAL (\n            SELECT il FROM _istruttori_della_lezione(l.slot_id, l.data) il\n            UNION\n            -- Lezione Singola Genitori (15 dic 2026): l''istruttore dello slot è avvisato sempre, anche con l''impegno ritirato\n            SELECT COALESCE(im.user_id, it.user_id)\n              FROM istruttori it LEFT JOIN istruttori_membri im ON im.istruttore_id = it.id\n             WHERE it.id = c.istruttore_id\n               AND v_riga->>''tipo_prenotazione'' = ''lezione_singola_genitori''\n               AND COALESCE(im.user_id, it.user_id) IS NOT NULL\n               AND NOT EXISTS (SELECT 1 FROM _istruttori_della_lezione(l.slot_id, l.data))\n          ) dd(u)',
    'CASE WHEN v_riga->>''tipo_prenotazione'' = ''lezione_singola_genitori'' THEN ''Lezione Singola Genitori'' ELSE _nome_lezione_completo(COALESCE(r.tipo_corso, r.tipo_old), v_fascia_p) END'
  ],
  ARRAY[1,1]);

SELECT pg_temp.lsge_fn('public.dati_avviso_prenotazione_istruttore(uuid,date,uuid)'::regprocedure,
  ARRAY[E'\n  ), lead AS ('],
  ARRAY[E'\n    UNION ALL\n    -- Corso Genitori (15 dic 2026): anche gli abbonati e le Prime Lezioni Genitori della stessa ora\n    SELECT p.id, p.nome, p.cognome, false\n      FROM corsi_attivi_settimanali c\n      JOIN iscrizioni_minori_slot x ON x.slot_id = c.id\n      JOIN iscrizioni_minori im ON im.id = x.iscrizione_id AND im.status = ''attiva'' AND (im.data_inizio IS NULL OR im.data_inizio <= p_data)\n      JOIN persone p ON p.id = im.persona_id\n     WHERE c.id = p_slot_id AND c.tipo_corso = ''genitori''\n    UNION ALL\n    SELECT p.id, p.nome, p.cognome, true\n      FROM corsi_attivi_settimanali c\n      JOIN corsi_attivi_settimanali cp ON cp.tipo_corso = ''prima_lezione_genitori'' AND cp.ora_inizio < c.ora_fine AND cp.ora_fine > c.ora_inizio\n      JOIN prenotazioni_prima_lezione pl ON pl.slot_id = cp.id AND pl.data_lezione = p_data AND pl.stato = ''prenotato''\n      JOIN lead_data ld ON ld.id = pl.lead_id\n      JOIN persone p ON p.id = ld.persona_id\n     WHERE c.id = p_slot_id AND c.tipo_corso = ''genitori''\n  ), lead AS ('],
  ARRAY[1]);

-- ── 6. compensi: la Lezione Singola Genitori fatta vale come presenza ────────
SELECT pg_temp.lsge_vista('public.v_compenso_lezioni'::regclass,
  ARRAY['(NOT ((c.tipo_corso = ''genitori''::text) AND (EXISTS ( SELECT 1'],
  ARRAY['(NOT (EXISTS ( SELECT 1 FROM prenotazioni_prima_lezione lsg WHERE ((lsg.slot_id = i.slot_id) AND (lsg.data_lezione = i.data) AND (lsg.stato = ''fatto''::text) AND (lsg.tipo_prenotazione = ''lezione_singola_genitori''::text))))) AND (NOT ((c.tipo_corso = ''genitori''::text) AND (EXISTS ( SELECT 1'],
  ARRAY[1]);

SELECT pg_temp.lsge_vista('public.v_compenso_turni_monitor'::regclass,
  ARRAY['''genitori''::text, ''senior''::text])) THEN ((EXISTS'],
  ARRAY['''genitori''::text, ''senior''::text])) THEN ((EXISTS ( SELECT 1 FROM prenotazioni_prima_lezione lsg WHERE ((lsg.slot_id = j.slot_id) AND (lsg.data_lezione = j.data) AND (lsg.stato = ''fatto''::text) AND (lsg.tipo_prenotazione = ''lezione_singola_genitori''::text)))) OR (EXISTS'],
  ARRAY[1]);

-- ── 7. niente mail Offerta Open dopo una lezione singola ─────────────────────
SELECT pg_temp.lsge_fn('public.cron_accoda_offerta_open()'::regprocedure,
  ARRAY['    WHERE ppl.presente = true'],
  ARRAY['    WHERE ppl.presente = true AND ppl.tipo_prenotazione IS NULL  -- le lezioni singole non sono Prime Lezioni'],
  ARRAY[1]);

-- ── 8. scheda, cronologia e diario ───────────────────────────────────────────
SELECT pg_temp.lsge_fn('public.get_scheda_allievo(uuid)'::regprocedure,
  ARRAY['LEFT JOIN istruttori i ON i.id=c.istruttore_id WHERE l.persona_id=p_persona_id)'],
  ARRAY['LEFT JOIN istruttori i ON i.id=c.istruttore_id WHERE l.persona_id=p_persona_id AND ppl.tipo_prenotazione IS DISTINCT FROM ''lezione_singola_genitori'')'],
  ARRAY[1]);

SELECT pg_temp.lsge_fn('public.get_timeline_persona(uuid)'::regprocedure,
  ARRAY[
    '''Prima Lezione prenotata · ''||',
    'CASE WHEN ppl.presente THEN ''Prima Lezione · PRESENTE'' ELSE ''Prima Lezione · assente'' END'
  ],
  ARRAY[
    'CASE WHEN ppl.tipo_prenotazione = ''lezione_singola_genitori'' THEN ''Lezione Singola Genitori prenotata · '' ELSE ''Prima Lezione prenotata · '' END||',
    'CASE WHEN ppl.tipo_prenotazione = ''lezione_singola_genitori'' THEN ''Lezione Singola Genitori'' ELSE ''Prima Lezione'' END || CASE WHEN ppl.presente THEN '' · PRESENTE'' ELSE '' · assente'' END'
  ],
  ARRAY[1,1]);

SELECT pg_temp.lsge_vista('public.timeline_persona'::regclass,
  ARRAY['(''Prima lezione · ''::text || replace(ppl.stato'],
  ARRAY['(CASE WHEN (ppl.tipo_prenotazione = ''lezione_singola_genitori''::text) THEN ''Lezione Singola Genitori · ''::text ELSE ''Prima lezione · ''::text END || replace(ppl.stato'],
  ARRAY[1]);

SELECT pg_temp.lsge_fn('public.get_diario_istruttori(integer,uuid)'::regprocedure,
  ARRAY[
    'SELECT ''prima'', (ppl.data_lezione',
    '|| COALESCE('' · ''||ld.esito_prima_lezione,'''')'
  ],
  ARRAY[
    'SELECT CASE WHEN ppl.tipo_prenotazione = ''lezione_singola_genitori'' THEN ''lezione'' ELSE ''prima'' END, (ppl.data_lezione',
    '|| CASE WHEN ppl.tipo_prenotazione = ''lezione_singola_genitori'' THEN '' · Lezione Singola Genitori'' ELSE COALESCE('' · ''||ld.esito_prima_lezione,'''') END'
  ],
  ARRAY[1,1]);

-- ── controlli finali (in transazione: se qualcosa non torna, niente resta scritto) ──
DO $chk$
DECLARE
  f text;
BEGIN
  IF EXISTS (SELECT 1 FROM corsi_attivi_settimanali WHERE tipo_corso = 'genitori' AND capienza_max IS DISTINCT FROM 10) THEN
    RAISE EXCEPTION 'capienza del Corso Genitori non portata a 10';
  END IF;
  FOREACH f IN ARRAY ARRAY['public.sposta_prima_lezione(uuid,uuid,date,boolean)', 'public.tg_avviso_prenotazione_istruttore()',
                           'public.get_scheda_allievo(uuid)', 'public.get_timeline_persona(uuid)', 'public.get_diario_istruttori(integer,uuid)'] LOOP
    IF position('lezione_singola_genitori' IN pg_get_functiondef(f::regprocedure)) = 0 THEN
      RAISE EXCEPTION 'sostituzione non applicata in %', f;
    END IF;
  END LOOP;
  IF position('lezione_singola_genitori' IN pg_get_viewdef('public.v_compenso_lezioni'::regclass)) = 0
     OR position('lezione_singola_genitori' IN pg_get_viewdef('public.v_compenso_turni_monitor'::regclass)) = 0 THEN
    RAISE EXCEPTION 'compensi non aggiornati';
  END IF;
  PERFORM * FROM conteggi_lezione_singola_genitori(CURRENT_DATE, CURRENT_DATE + 21);
  RAISE NOTICE 'Lezione Singola Genitori: tutto a posto';
END
$chk$;

ROLLBACK;
