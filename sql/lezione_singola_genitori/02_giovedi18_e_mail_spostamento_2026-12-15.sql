-- ════════════════════════════════════════════════════════════════════════════
-- LEZIONE SINGOLA GENITORI · 02 · 2026-12-15 (decisioni Marco 15 dic 2026)
--
-- A. LEZIONE SOSPESA CHE SI ACCENDE CON LA PRIMA PRENOTAZIONE (giovedì 18–19)
--    Vale per gli slot del Corso Genitori con il piano istruttori spento
--    (slot_piano_staff.attivo = false, nessuna riga accesa). Oggi: solo giovedì 18–19.
--    - prima Lezione Singola Genitori prenotata per una data → nasce l'impegno
--      'previsto' dell'istruttore scritto nel piano, solo per quella data;
--    - se quel giorno l'istruttore non c'è, entra il sostituto SOLO se è già scritto
--      nel piano dello slot (sostituto_user_id). Se non è scritto: nessun sostituto;
--    - se si toglie dopo ("non ci sono", assente), vale la stessa regola;
--    - ultima prenotazione annullata o spostata → l'impegno creato qui viene ritirato.
--    Il piano resta spento: le altre date restano sospese, senza impegno né compenso.
--    Non si tocca nessun impegno creato da altri e nessuno slot con il piano acceso.
--
-- B. MAIL AL GENITORE QUANDO LA LEZIONE SI SPOSTA
--    Cambio di data o slot di una Lezione Singola Genitori prenotata → evento
--    'lezione_singola_genitori.spostata', spedito da kataclimb-notifiche v3.15.
--    Solo mail, all'indirizzo della persona (quello usato per prenotare).
--    tg_prima_lezione_spostata (Prime Lezioni) NON si tocca.
--
-- Un errore qui non blocca mai una prenotazione o uno spostamento: diventa un WARNING.
--
-- ⚠️ ORDINE: 01 → kataclimb-notifiche v3.15 → 02. Con la v3.14 l'evento B va in errore.
-- ⚠️ Per provare le due parti con righe finte, 01 e 02 vanno nella stessa transazione
--    (il tipo 'lezione_singola_genitori' lo ammette il vincolo del file 01).
-- ⚠️ Finisce con ROLLBACK: per applicarlo davvero sostituire l'ultima riga con COMMIT.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

-- ── A1. accende la lezione di una data ───────────────────────────────────────
CREATE OR REPLACE FUNCTION public._lezione_genitori_attiva(p_slot_id uuid, p_data date)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  c       corsi_attivi_settimanali%ROWTYPE;
  p       slot_piano_staff%ROWTYPE;
  v_chi   uuid;
  v_nota  text;
BEGIN
  IF p_slot_id IS NULL OR p_data IS NULL OR p_data < (now() AT TIME ZONE 'Europe/Rome')::date THEN RETURN; END IF;

  SELECT * INTO c FROM corsi_attivi_settimanali
   WHERE id = p_slot_id AND tipo_corso = 'genitori' AND status = 'attivo' AND data_evento IS NULL;
  IF NOT FOUND THEN RETURN; END IF;

  -- piano acceso: agli impegni pensa già genera_impegni_lezioni
  IF EXISTS (SELECT 1 FROM slot_piano_staff WHERE slot_id = p_slot_id AND attivo) THEN RETURN; END IF;

  -- due prenotazioni quasi insieme: una alla volta
  PERFORM pg_advisory_xact_lock(hashtext('lezione_genitori:' || p_slot_id || ':' || p_data));

  IF NOT EXISTS (SELECT 1 FROM prenotazioni_prima_lezione
                  WHERE slot_id = p_slot_id AND data_lezione = p_data
                    AND tipo_prenotazione = 'lezione_singola_genitori' AND stato = 'prenotato') THEN RETURN; END IF;

  -- c'è già chi la tiene
  IF EXISTS (SELECT 1 FROM impegni_staff
              WHERE slot_id = p_slot_id AND data = p_data AND tipo = 'lezione'
                AND stato IN ('previsto','presente','da_confermare')) THEN RETURN; END IF;

  SELECT * INTO p FROM slot_piano_staff
   WHERE slot_id = p_slot_id AND ruolo = 'conduce' ORDER BY created_at LIMIT 1;
  IF NOT FOUND THEN
    RAISE WARNING 'Lezione Singola Genitori: nessun istruttore nel piano dello slot %', p_slot_id;
    RETURN;
  END IF;

  -- prima l'istruttore, poi il sostituto scritto nello slot. Salta chi ha segnato "non ci sono"
  -- e chi si è già tolto da questa data (un impegno ritirato da A2 invece si riprende)
  SELECT x.user_id, x.nota INTO v_chi, v_nota
    FROM (VALUES (1, p.user_id,           'attivata da Lezione Singola Genitori'),
                 (2, p.sostituto_user_id, 'attivata da Lezione Singola Genitori · sostituto da piano')) AS x(ord, user_id, nota)
   WHERE x.user_id IS NOT NULL
     AND NOT staff_indisponibile(x.user_id, p_data, c.ora_inizio, c.ora_fine)
     AND NOT EXISTS (SELECT 1 FROM impegni_staff i
                      WHERE i.user_id = x.user_id AND i.slot_id = p_slot_id AND i.data = p_data AND i.tipo = 'lezione'
                        AND COALESCE(i.note, '') NOT LIKE '%ritirato: nessun prenotato')
   ORDER BY x.ord LIMIT 1;

  IF v_chi IS NULL THEN
    RAISE WARNING 'Lezione Singola Genitori: nessun istruttore disponibile per lo slot % il %', p_slot_id, p_data;
    RETURN;
  END IF;

  INSERT INTO impegni_staff (user_id, tipo, slot_id, data, ora_inizio, ora_fine, ruolo, stato, compenso_tipo, da_piano, note)
  VALUES (v_chi, 'lezione', p_slot_id, p_data, c.ora_inizio, c.ora_fine, p.ruolo, 'previsto',
          CASE WHEN v_chi = p.user_id THEN p.compenso_tipo ELSE _compenso_tipo_staff(v_chi, p_slot_id, p.compenso_tipo) END,
          true, v_nota)
  ON CONFLICT (user_id, data, ora_inizio, (COALESCE(slot_id, '00000000-0000-0000-0000-000000000000'::uuid)))
  DO UPDATE SET stato = 'previsto', note = EXCLUDED.note, updated_at = now()
   WHERE impegni_staff.stato = 'ritirato' AND impegni_staff.note LIKE '%ritirato: nessun prenotato';
END
$function$;

COMMENT ON FUNCTION public._lezione_genitori_attiva(uuid, date) IS
  'Lezione Singola Genitori (15 dic 2026): con una prenotazione su uno slot del Corso Genitori a piano spento crea l''impegno per quella data. Istruttore del piano, o sostituto solo se scritto nel piano.';

-- ── A2. la rispegne se non resta nessuno ─────────────────────────────────────
CREATE OR REPLACE FUNCTION public._lezione_genitori_ritira(p_slot_id uuid, p_data date)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  IF p_slot_id IS NULL OR p_data IS NULL OR p_data < (now() AT TIME ZONE 'Europe/Rome')::date THEN RETURN; END IF;
  IF EXISTS (SELECT 1 FROM slot_piano_staff WHERE slot_id = p_slot_id AND attivo) THEN RETURN; END IF;

  PERFORM pg_advisory_xact_lock(hashtext('lezione_genitori:' || p_slot_id || ':' || p_data));

  IF EXISTS (SELECT 1 FROM prenotazioni_prima_lezione
              WHERE slot_id = p_slot_id AND data_lezione = p_data
                AND tipo_prenotazione = 'lezione_singola_genitori'
                AND stato IN ('prenotato','fatto','no_show')) THEN RETURN; END IF;

  -- solo gli impegni nati da A1 e non ancora svolti
  UPDATE impegni_staff
     SET stato = 'ritirato', updated_at = now(), note = note || ' · ritirato: nessun prenotato'
   WHERE slot_id = p_slot_id AND data = p_data AND tipo = 'lezione' AND stato = 'previsto'
     AND note LIKE 'attivata da Lezione Singola Genitori%';
END
$function$;

COMMENT ON FUNCTION public._lezione_genitori_ritira(uuid, date) IS
  'Lezione Singola Genitori (15 dic 2026): senza più prenotati ritira l''impegno creato da _lezione_genitori_attiva per quella data.';

REVOKE ALL ON FUNCTION public._lezione_genitori_attiva(uuid, date) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._lezione_genitori_ritira(uuid, date) FROM PUBLIC, anon, authenticated;

-- ── A3. trigger sulle prenotazioni ───────────────────────────────────────────
-- I trigger AFTER partono in ordine alfabetico. L'avviso all'istruttore è
-- trg_avviso_prenotazione_istruttore, quindi:
--   trg_attiva_lezione_genitori  → PRIMA: l'avviso trova già l'impegno
--   trg_ritira_lezione_genitori  → DOPO: chi aveva la lezione riceve ancora l'avviso di annullo
CREATE OR REPLACE FUNCTION public.tg_lezione_genitori_attiva()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  BEGIN
    IF NEW.tipo_prenotazione = 'lezione_singola_genitori' AND NEW.stato = 'prenotato' THEN
      PERFORM _lezione_genitori_attiva(NEW.slot_id, NEW.data_lezione);
    END IF;
  EXCEPTION WHEN OTHERS THEN
    RAISE WARNING 'Lezione Singola Genitori: impegno non creato per la prenotazione % — %', NEW.id, SQLERRM;
  END;
  RETURN NULL;
END
$function$;

CREATE OR REPLACE FUNCTION public.tg_lezione_genitori_ritira()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  BEGIN
    IF OLD.tipo_prenotazione = 'lezione_singola_genitori' THEN
      PERFORM _lezione_genitori_ritira(OLD.slot_id, OLD.data_lezione);
    END IF;
  EXCEPTION WHEN OTHERS THEN
    RAISE WARNING 'Lezione Singola Genitori: impegno non ritirato per la prenotazione % — %', OLD.id, SQLERRM;
  END;
  RETURN NULL;
END
$function$;

DROP TRIGGER IF EXISTS trg_attiva_lezione_genitori ON public.prenotazioni_prima_lezione;
CREATE TRIGGER trg_attiva_lezione_genitori
  AFTER INSERT OR UPDATE OF stato, slot_id, data_lezione ON public.prenotazioni_prima_lezione
  FOR EACH ROW EXECUTE FUNCTION public.tg_lezione_genitori_attiva();

DROP TRIGGER IF EXISTS trg_ritira_lezione_genitori ON public.prenotazioni_prima_lezione;
CREATE TRIGGER trg_ritira_lezione_genitori
  AFTER DELETE OR UPDATE OF stato, slot_id, data_lezione ON public.prenotazioni_prima_lezione
  FOR EACH ROW EXECUTE FUNCTION public.tg_lezione_genitori_ritira();

-- ── A4. l'istruttore si toglie dopo: sostituto, se scritto nel piano ─────────
-- tg_sostituto_da_piano guarda solo i piani accesi; questo copre i soli impegni di A1.
CREATE OR REPLACE FUNCTION public.tg_lezione_genitori_sostituto()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  IF COALESCE(current_setting('kc.no_sostituto', true), '0') = '1' THEN RETURN NULL; END IF;
  BEGIN
    IF EXISTS (SELECT 1 FROM giorni_chiusi WHERE data = NEW.data)
       OR EXISTS (SELECT 1 FROM slot_chiusure WHERE slot_id = NEW.slot_id AND data = NEW.data) THEN RETURN NULL; END IF;
    PERFORM _lezione_genitori_attiva(NEW.slot_id, NEW.data);
  EXCEPTION WHEN OTHERS THEN
    RAISE WARNING 'Lezione Singola Genitori: sostituto non inserito per l''impegno % — %', NEW.id, SQLERRM;
  END;
  RETURN NULL;
END
$function$;

DROP TRIGGER IF EXISTS trg_lezione_genitori_sostituto ON public.impegni_staff;
CREATE TRIGGER trg_lezione_genitori_sostituto
  AFTER UPDATE OF stato ON public.impegni_staff
  FOR EACH ROW
  WHEN (NEW.tipo = 'lezione' AND NEW.stato IN ('ritirato','assente') AND OLD.stato NOT IN ('ritirato','assente')
        AND NEW.note LIKE 'attivata da Lezione Singola Genitori%')
  EXECUTE FUNCTION public.tg_lezione_genitori_sostituto();

-- ── B. mail al genitore quando la lezione si sposta ──────────────────────────
CREATE OR REPLACE FUNCTION public.tg_lezione_singola_genitori_spostata()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_nome  text;
  v_email text;
  v_vecchia_ora text;
  c record;
BEGIN
  BEGIN
    SELECT p.nome, lower(trim(p.email)) INTO v_nome, v_email
      FROM lead_data ld JOIN persone p ON p.id = ld.persona_id
     WHERE ld.id = NEW.lead_id;
    IF COALESCE(v_email, '') = '' THEN
      RAISE WARNING 'lezione_singola_genitori.spostata: nessuna email per la prenotazione % — mail NON accodata', NEW.id;
      RETURN NULL;
    END IF;

    SELECT to_char(cas.ora_inizio, 'HH24:MI') AS ora, to_char(cas.ora_fine, 'HH24:MI') AS ora_fine, i.nome AS istruttore
      INTO c
      FROM corsi_attivi_settimanali cas LEFT JOIN istruttori i ON i.id = cas.istruttore_id
     WHERE cas.id = NEW.slot_id;
    SELECT to_char(ora_inizio, 'HH24:MI') INTO v_vecchia_ora FROM corsi_attivi_settimanali WHERE id = OLD.slot_id;

    PERFORM registra_evento_notifica(
      'lezione_singola_genitori.spostata', NULL, 'email',
      jsonb_strip_nulls(jsonb_build_object(
        'prenotazione_id', NEW.id,
        'email',        v_email,
        'nome',         v_nome,
        'data_vecchia', OLD.data_lezione,
        'ora_vecchia',  v_vecchia_ora,
        'data_nuova',   NEW.data_lezione,
        'ora',          c.ora,
        'ora_fine',     c.ora_fine,
        'istruttore',   c.istruttore
      )),
      now(),
      'lezione_singola_genitori.spostata:' || NEW.id || ':' || NEW.data_lezione || ':' || NEW.slot_id
        || ':' || to_char(now(), 'YYYYMMDDHH24MI')
    );
  EXCEPTION WHEN OTHERS THEN
    RAISE WARNING 'lezione_singola_genitori.spostata: evento non accodato per la prenotazione % — %', NEW.id, SQLERRM;
  END;
  RETURN NULL;
END
$function$;

DROP TRIGGER IF EXISTS trg_lezione_singola_genitori_spostata ON public.prenotazioni_prima_lezione;
CREATE TRIGGER trg_lezione_singola_genitori_spostata
  AFTER UPDATE OF data_lezione, slot_id ON public.prenotazioni_prima_lezione
  FOR EACH ROW
  WHEN (NEW.tipo_prenotazione = 'lezione_singola_genitori' AND NEW.stato = 'prenotato'
        AND (OLD.data_lezione IS DISTINCT FROM NEW.data_lezione OR OLD.slot_id IS DISTINCT FROM NEW.slot_id))
  EXECUTE FUNCTION public.tg_lezione_singola_genitori_spostata();

REVOKE ALL ON FUNCTION public.tg_lezione_genitori_attiva() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.tg_lezione_genitori_ritira() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.tg_lezione_genitori_sostituto() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.tg_lezione_singola_genitori_spostata() FROM PUBLIC, anon, authenticated;

-- ── controlli finali ─────────────────────────────────────────────────────────
DO $chk$
DECLARE
  r record;
BEGIN
  IF (SELECT count(*) FROM pg_trigger WHERE NOT tgisinternal
       AND (tgrelid, tgname) IN (
         ('public.prenotazioni_prima_lezione'::regclass, 'trg_attiva_lezione_genitori'::name),
         ('public.prenotazioni_prima_lezione'::regclass, 'trg_ritira_lezione_genitori'::name),
         ('public.prenotazioni_prima_lezione'::regclass, 'trg_lezione_singola_genitori_spostata'::name),
         ('public.impegni_staff'::regclass,              'trg_lezione_genitori_sostituto'::name))) <> 4 THEN
    RAISE EXCEPTION 'trigger mancanti';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid = 'public.prenotazioni_prima_lezione'::regclass
                  AND tgname = 'trg_avviso_prenotazione_istruttore') THEN
    RAISE EXCEPTION 'trg_avviso_prenotazione_istruttore non c''è più: rivedere l''ordine dei trigger';
  END IF;
  IF to_regprocedure('public.conteggi_lezione_singola_genitori(date,date)') IS NULL THEN
    RAISE WARNING 'il file 01 non è ancora applicato: va prima di questo';
  END IF;
  FOR r IN
    SELECT c.giorno_settimana, c.ora_inizio, p.user_id, p.sostituto_user_id
      FROM slot_piano_staff p JOIN corsi_attivi_settimanali c ON c.id = p.slot_id
     WHERE c.tipo_corso = 'genitori' AND c.status = 'attivo'
       AND NOT EXISTS (SELECT 1 FROM slot_piano_staff a WHERE a.slot_id = c.id AND a.attivo)
  LOOP
    RAISE NOTICE 'si accende con la prenotazione: giorno % ore %, istruttore %, sostituto %',
      r.giorno_settimana, r.ora_inizio, _nome_staff(r.user_id), COALESCE(_nome_staff(r.sostituto_user_id), 'NESSUNO');
  END LOOP;
END
$chk$;

ROLLBACK;
