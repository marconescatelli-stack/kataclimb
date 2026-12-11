-- ════════════════════════════════════════════════════════════════════════════
-- LEZIONE SINGOLA DI GRUPPO · v1 · 2026-12-11 (decisione Marco 11 dic 2026)
--
-- Una lezione singola a 20 € dentro il Corso Bambini, per i bambini che vengono
-- dalle Lezioni Private Bambini. NON è una Prima Lezione.
--
-- La prenotazione sta dove la scrive la Lezione Privata Bambini
-- (prenotazioni_prima_lezione), agganciata allo slot del Corso Bambini
-- (tipo_corso 'bambini', fascia 'bambini') e al figlio. Per tenerla fuori da
-- tutto quello che riguarda le Prime Lezioni serve un segno sulla riga:
--   prenotazioni_prima_lezione.tipo_prenotazione = 'lezione_singola_gruppo'
--   (NULL = come oggi: Prima Lezione, Lezione Privata Bambini, scuole).
--
-- Cosa fa questo file (solo AGGIUNTE; le funzioni esistenti cambiano solo per
-- escludere le righe marcate, sostituendo frammenti esatti del loro testo live):
--   1. colonna tipo_prenotazione + vincolo
--   2. lezione_singola_gruppo_posti()  = UNICA costante: bambini in Lezione
--      Singola di Gruppo per lezione (oggi 1). La leggono Worker, pagina, agenda
--      e sposta_prima_lezione.
--   3. conteggi_lezione_singola_gruppo(dal, al): posti occupati per lezione
--      (solo numeri, aperta ad anon per la pagina riservata)
--   4. funnel e flag della Prima Lezione NON toccati da queste righe:
--      marca_presenza_prima_lezione (prima_paid, funnel_stage), _sync_prima_done (prima_done)
--   5. conteggi e liste delle Prime Lezioni senza queste righe:
--      conteggi_prima_lezione, get_rendiconto, get_miei_allievi,
--      get_questionari_persona, accredita_pagamento_manuale
--   6. nessuna mail delle Prime Lezioni per queste righe (cron_genera_eventi_mattutini:
--      promemoria del giorno prima, avviso staff del giorno, "come arrivare" del
--      giorno, questionario del giorno dopo; tg_prima_lezione_spostata: la mail
--      "Prima Lezione spostata" non parte, lo spostamento si concorda su WhatsApp)
--   7. sposta_prima_lezione: la Lezione Singola di Gruppo si sposta solo su un'altra
--      lezione del Corso Bambini, con la sua capienza (lezione_singola_gruppo_posti)
--
-- Nessun compenso nuovo: nessun trigger crea impegni all'inserimento; v_compenso_lezioni
-- paga il Corso Bambini come oggi (la riga non entra nel ramo prima_lezione%).
--
-- Ogni sostituzione controlla che il frammento compaia esattamente il numero di
-- volte atteso: se il testo live è cambiato, l'intero file si ferma e non scrive nulla.
--
-- ⚠️ Finisce con ROLLBACK: per applicarlo davvero sostituire l'ultima riga con COMMIT.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

-- ── 1. colonna ───────────────────────────────────────────────────────────────
ALTER TABLE public.prenotazioni_prima_lezione
  ADD COLUMN IF NOT EXISTS tipo_prenotazione text;

ALTER TABLE public.prenotazioni_prima_lezione
  DROP CONSTRAINT IF EXISTS prenotazioni_prima_lezione_tipo_prenotazione_check;
ALTER TABLE public.prenotazioni_prima_lezione
  ADD CONSTRAINT prenotazioni_prima_lezione_tipo_prenotazione_check
  CHECK (tipo_prenotazione IS NULL OR tipo_prenotazione = 'lezione_singola_gruppo');

COMMENT ON COLUMN public.prenotazioni_prima_lezione.tipo_prenotazione IS
  'NULL = Prima Lezione / Lezione Privata Bambini / scuole (come prima). '
  '''lezione_singola_gruppo'' = Lezione Singola di Gruppo nel Corso Bambini (stripe-worker v3.108, 11 dic 2026): '
  'non è una Prima Lezione, fuori da conteggi, funnel e mail delle Prime Lezioni.';

-- ── 2. l'unica costante ──────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.lezione_singola_gruppo_posti()
RETURNS integer
LANGUAGE sql
STABLE
SET search_path TO 'public'
AS $function$
  -- Bambini in Lezione Singola di Gruppo per lezione (slot + data). Per cambiarlo basta questo numero.
  SELECT 1;
$function$;

COMMENT ON FUNCTION public.lezione_singola_gruppo_posti() IS
  'Lezione Singola di Gruppo (11 dic 2026): bambini ammessi per lezione del Corso Bambini. Unica costante, letta da Worker, pagina, agenda e sposta_prima_lezione.';

GRANT EXECUTE ON FUNCTION public.lezione_singola_gruppo_posti() TO anon, authenticated;

-- ── 3. posti occupati per la pagina riservata ────────────────────────────────
CREATE OR REPLACE FUNCTION public.conteggi_lezione_singola_gruppo(p_dal date, p_al date)
RETURNS TABLE(slot_id uuid, data_lezione date, occupati integer)
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $function$
  -- Solo numeri, nessun dato di persone. Finestra massima 62 giorni.
  SELECT p.slot_id, p.data_lezione, count(*)::int AS occupati
  FROM prenotazioni_prima_lezione p
  WHERE p.tipo_prenotazione = 'lezione_singola_gruppo'
    AND p.data_lezione BETWEEN p_dal AND LEAST(p_al, p_dal + 62)
    AND p.stato IN ('prenotato','fatto','no_show','in_attesa_pagamento')
  GROUP BY p.slot_id, p.data_lezione;
$function$;

GRANT EXECUTE ON FUNCTION public.conteggi_lezione_singola_gruppo(date, date) TO anon, authenticated;

-- ── strumento temporaneo: sostituisce frammenti esatti nel testo live di una funzione ──
CREATE FUNCTION pg_temp.lsg_patch(p_fn regprocedure, p_da text[], p_a text[], p_attese int[])
RETURNS void
LANGUAGE plpgsql
AS $patch$
DECLARE
  d text := pg_get_functiondef(p_fn);
  n int;
BEGIN
  FOR i IN 1 .. array_length(p_da, 1) LOOP
    n := (length(d) - length(replace(d, p_da[i], ''))) / length(p_da[i]);
    IF n IS DISTINCT FROM p_attese[i] THEN
      RAISE EXCEPTION 'Lezione Singola di Gruppo: in % il frammento % compare % volte invece di %: testo live cambiato, mi fermo',
        p_fn, i, n, p_attese[i];
    END IF;
    d := replace(d, p_da[i], p_a[i]);
  END LOOP;
  EXECUTE d;
END
$patch$;

-- ── 4. funnel e flag della Prima Lezione ─────────────────────────────────────
SELECT pg_temp.lsg_patch('public.marca_presenza_prima_lezione(uuid,text)'::regprocedure,
  ARRAY[
    '  v_funnel_nuovo  text := NULL;',
    'SELECT pp.stato, pp.lead_id, pp.data_lezione, c.converted_profile_id, c.funnel_stage',
    'INTO v_stato_attuale, v_lead_id, v_data_lezione, v_profile_id, v_funnel_attuale',
    'IF p_nuovo_stato = ''fatto'' AND v_profile_id IS NOT NULL THEN',
    'AND v_funnel_attuale IN (''nuovo'',''contattato'',''prenotato_prima_lezione'',''da_riprogrammare'') THEN',
    '(p_nuovo_stato = ''fatto'' AND v_profile_id IS NOT NULL)'
  ],
  ARRAY[
    E'  v_funnel_nuovo  text := NULL;\n  v_tipo_pren     text;  -- v lezione_singola_gruppo 11 dic 2026',
    'SELECT pp.stato, pp.lead_id, pp.data_lezione, c.converted_profile_id, c.funnel_stage, pp.tipo_prenotazione',
    'INTO v_stato_attuale, v_lead_id, v_data_lezione, v_profile_id, v_funnel_attuale, v_tipo_pren',
    'IF p_nuovo_stato = ''fatto'' AND v_profile_id IS NOT NULL AND v_tipo_pren IS NULL THEN  -- Lezione Singola di Gruppo: niente prima_paid',
    'AND v_tipo_pren IS NULL AND v_funnel_attuale IN (''nuovo'',''contattato'',''prenotato_prima_lezione'',''da_riprogrammare'') THEN  -- Lezione Singola di Gruppo: funnel invariato',
    '(p_nuovo_stato = ''fatto'' AND v_profile_id IS NOT NULL AND v_tipo_pren IS NULL)'
  ],
  ARRAY[1,1,1,1,1,1]);

SELECT pg_temp.lsg_patch('public._sync_prima_done()'::regprocedure,
  ARRAY['  IF COALESCE(NEW.presente,false) = true OR NEW.stato = ''fatto'' THEN'],
  ARRAY['  IF NEW.tipo_prenotazione IS NULL AND (COALESCE(NEW.presente,false) = true OR NEW.stato = ''fatto'') THEN  -- Lezione Singola di Gruppo: prima_done invariato'],
  ARRAY[1]);

-- ── 5. conteggi e liste delle Prime Lezioni ──────────────────────────────────
SELECT pg_temp.lsg_patch('public.conteggi_prima_lezione(date,date)'::regprocedure,
  ARRAY['    AND p.stato IN (''prenotato'',''fatto'',''no_show'',''in_attesa_pagamento'')'],
  ARRAY['    AND p.stato IN (''prenotato'',''fatto'',''no_show'',''in_attesa_pagamento'') AND p.tipo_prenotazione IS NULL'],
  ARRAY[1]);

SELECT pg_temp.lsg_patch('public.get_rendiconto()'::regprocedure,
  ARRAY['FROM prenotazioni_prima_lezione ppl WHERE ppl.stato='],
  ARRAY['FROM prenotazioni_prima_lezione ppl WHERE ppl.tipo_prenotazione IS NULL AND ppl.stato='],
  ARRAY[2]);

SELECT pg_temp.lsg_patch('public.get_miei_allievi()'::regprocedure,
  ARRAY['WHERE ppl.data_lezione >= CURRENT_DATE-90 AND ppl.stato IN (''fatto'',''prenotato'')'],
  ARRAY['WHERE ppl.data_lezione >= CURRENT_DATE-90 AND ppl.stato IN (''fatto'',''prenotato'') AND ppl.tipo_prenotazione IS NULL'],
  ARRAY[1]);

SELECT pg_temp.lsg_patch('public.get_questionari_persona(uuid)'::regprocedure,
  ARRAY['  WHERE ld.persona_id = p_persona_id'],
  ARRAY['  WHERE ld.persona_id = p_persona_id AND ppl.tipo_prenotazione IS NULL'],
  ARRAY[1]);

SELECT pg_temp.lsg_patch('public.accredita_pagamento_manuale(uuid,text,text,text,date)'::regprocedure,
  ARRAY['WHERE ppl.lead_id = v_lead_data_id'],
  ARRAY['WHERE ppl.lead_id = v_lead_data_id AND ppl.tipo_prenotazione IS NULL'],
  ARRAY[1]);

-- ── 6. nessuna mail delle Prime Lezioni ──────────────────────────────────────
-- Blocchi 4 (promemoria giorno prima), 5 (avviso staff del giorno), 6 (questionario
-- del giorno dopo): stesso JOIN seguito dal WHERE. Blocco 7 ("come arrivare" del
-- giorno): JOIN istruttori prima del WHERE. Il blocco della privata (cas.tipo_corso =
-- 'prima_lezione_privata') non è toccato.
SELECT pg_temp.lsg_patch('public.cron_genera_eventi_mattutini()'::regprocedure,
  ARRAY[
    E'JOIN corsi_attivi_settimanali cas ON cas.id = ppl.slot_id\n    WHERE ppl.',
    E'LEFT JOIN istruttori ist ON ist.id = cas.istruttore_id\n    WHERE ppl.stato = ''prenotato'''
  ],
  ARRAY[
    E'JOIN corsi_attivi_settimanali cas ON cas.id = ppl.slot_id\n    WHERE ppl.tipo_prenotazione IS NULL AND ppl.',
    E'LEFT JOIN istruttori ist ON ist.id = cas.istruttore_id\n    WHERE ppl.tipo_prenotazione IS NULL AND ppl.stato = ''prenotato'''
  ],
  ARRAY[3,1]);

SELECT pg_temp.lsg_patch('public.tg_prima_lezione_spostata()'::regprocedure,
  ARRAY['  IF NEW.stato <> ''prenotato'' THEN'],
  ARRAY['  IF NEW.stato <> ''prenotato'' OR NEW.tipo_prenotazione IS NOT NULL THEN  -- Lezione Singola di Gruppo: niente mail "Prima Lezione spostata"'],
  ARRAY[1]);

-- ── 7. spostare una Lezione Singola di Gruppo ────────────────────────────────
SELECT pg_temp.lsg_patch('public.sposta_prima_lezione(uuid,uuid,date,boolean)'::regprocedure,
  ARRAY[
    '  IF v_new_slot.tipo_corso NOT LIKE ''prima_lezione%'' THEN',
    '  v_cap := v_new_slot.capienza_max;',
    '      AND NOT (id = ANY(v_ids));'
  ],
  ARRAY[
    E'  IF v_p.tipo_prenotazione = ''lezione_singola_gruppo'' THEN\n    -- Lezione Singola di Gruppo (11 dic 2026): solo su un''altra lezione del Corso Bambini\n    IF v_new_slot.tipo_corso <> ''bambini'' OR v_new_slot.fascia <> ''bambini'' THEN\n      RAISE EXCEPTION ''La Lezione Singola di Gruppo si sposta solo su una lezione del Corso Bambini'';\n    END IF;\n  ELSIF v_new_slot.tipo_corso NOT LIKE ''prima_lezione%'' THEN',
    E'  v_cap := CASE WHEN v_p.tipo_prenotazione = ''lezione_singola_gruppo'' THEN lezione_singola_gruppo_posti() ELSE v_new_slot.capienza_max END;',
    E'      AND NOT (id = ANY(v_ids))\n      AND tipo_prenotazione IS NOT DISTINCT FROM v_p.tipo_prenotazione;'
  ],
  ARRAY[1,1,1]);

-- ── controlli finali (in transazione: se qualcosa non torna, niente resta scritto) ──
DO $chk$
BEGIN
  IF lezione_singola_gruppo_posti() <> 1 THEN RAISE EXCEPTION 'costante non letta'; END IF;
  IF position('tipo_prenotazione' IN pg_get_functiondef('public.cron_genera_eventi_mattutini()'::regprocedure)) = 0
     OR position('lezione_singola_gruppo_posti' IN pg_get_functiondef('public.sposta_prima_lezione(uuid,uuid,date,boolean)'::regprocedure)) = 0
     OR position('v_tipo_pren' IN pg_get_functiondef('public.marca_presenza_prima_lezione(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION 'sostituzioni non applicate';
  END IF;
  RAISE NOTICE 'Lezione Singola di Gruppo: tutto a posto';
END
$chk$;

ROLLBACK;
