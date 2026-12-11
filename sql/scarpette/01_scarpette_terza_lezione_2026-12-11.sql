-- ════════════════════════════════════════════════════════════════════════════════════
-- sql/scarpette/01_scarpette_terza_lezione_2026-12-11.sql
-- SCARPETTE: AVVISO ALLA TERZA LEZIONE + "PORTA LE TUE SCARPETTE" NEI PROMEMORIA (Marco, 11 dic 2026)
--
-- Regola: l'Accademia fornisce le scarpette per le prime 4 lezioni; dopo servono le proprie
-- e si chiede all'istruttore quali prendere. Vale per tutti.
--
-- PRIMA di questo SQL deve essere online kataclimb-notifiche v3.12 (conosce scarpette.terza_lezione
-- e la riga "Porta le tue scarpette." nei promemoria).
--
-- LEZIONE FATTA (una = persona + orario + data, senza doppioni fra le fonti):
--   1. prenotazioni_prima_lezione stato 'fatto' (persona da lead_data): Prime Lezioni, Lezione Privata
--      Bambini, Lezione Singola di Gruppo (e le vecchie Prime Lezioni su orari Open/Evo Corda);
--   2. prenotazioni_corso stato 'presente' (persona da profile_data): Open, Advance, Intro Corda, Evo Corda;
--   3. presenze_abbonati stato 'presente' (persona diretta): Corso Bambini, Evo Ragazzi, Expert, Genitori,
--      Giovani, Senior, Fly. ATTENZIONE: si segnano solo dal 23/11/2026 (agenda v3.119).
--
-- COSA FA
--   a) tabella scarpette_avvisi: una riga per persona = mai due volte (avvisato | gia_oltre | saltato);
--   b) _lezioni_fatte() e _lezioni_fatte_n(persona): il conteggio, chiusi al pubblico;
--   c) _scarpette_destinatario(persona): adulto → il suo account; minore (relazione genitore_figlio o
--      tutore) → il genitore (tutore_user_id, poi il genitore pagante). Se il genitore non ha un account nel
--      portale (molti genitori del Corso Bambini) l'evento parte con user_id NULL e l'email del genitore nel
--      payload, come promemoria.festa. NON usa _referente_notifica, che per i bambini con profilo nel portale
--      restituisce l'account del bambino (senza email);
--   d) _scarpette_terza_lezione_avvisa(): chi è a 3 lezioni esatte, il giorno dopo la terza, riceve
--      scarpette.terza_lezione (adulto mail+push, genitore mail) e chi ha tenuto quella lezione una push;
--      chi è già oltre 3 senza avviso (presenze segnate tardi) → 'saltato', nessun messaggio;
--   e) PRIMA ESECUZIONE: nessun avviso a chi è già arrivato. Righe 'gia_oltre' per
--      - chi ha più di 3 lezioni, o 3 con la terza prima di ieri;
--      - chi ha un abbonamento (iscrizioni_minori) iniziato prima del 23/11/2026: le sue presenze si
--        segnano solo da quella data, quindi il conteggio è più basso del vero;
--   f) cron_genera_eventi_mattutini: blocco 12 (avviso, con EXCEPTION come i blocchi 10 e 11) e
--      'lezioni_fatte' nel payload di promemoria.lezione (blocco 1) e del promemoria della Lezione
--      Privata Bambini (blocco 4, solo tipo_corso prima_lezione_privata). Il resto VERBATIM.
--
-- Finisce con ROLLBACK: per applicarlo davvero togliere l'ultima riga e mettere COMMIT.
-- ════════════════════════════════════════════════════════════════════════════════════
BEGIN;

-- a) registro: una riga per persona
CREATE TABLE public.scarpette_avvisi (
  persona_id     uuid PRIMARY KEY REFERENCES public.persone(id) ON DELETE CASCADE,
  esito          text NOT NULL CHECK (esito IN ('avvisato', 'gia_oltre', 'saltato')),
  lezioni_fatte  int  NOT NULL,
  terza_data     date,
  terza_slot_id  uuid,
  nota           text,
  created_at     timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE public.scarpette_avvisi IS
  'Scarpette (sql/scarpette/01, 11 dic 2026): avviso alla terza lezione, una volta per persona. avvisato = messaggi accodati; gia_oltre = già oltre al via (11/12/2026), nessun avviso; saltato = oltre 3 senza avviso (presenze segnate in ritardo).';
ALTER TABLE public.scarpette_avvisi ENABLE ROW LEVEL SECURITY;
CREATE POLICY scarpette_avvisi_staff_read ON public.scarpette_avvisi FOR SELECT USING (is_staff());
REVOKE ALL ON public.scarpette_avvisi FROM anon;
GRANT SELECT ON public.scarpette_avvisi TO authenticated;

-- b) lezioni fatte
CREATE FUNCTION public._lezioni_fatte()
RETURNS TABLE(persona_id uuid, slot_id uuid, data_lezione date)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT ld.persona_id, p.slot_id, p.data_lezione
    FROM prenotazioni_prima_lezione p JOIN lead_data ld ON ld.id = p.lead_id
   WHERE p.stato = 'fatto' AND ld.persona_id IS NOT NULL
  UNION
  SELECT pd.persona_id, c.slot_id, c.data_lezione
    FROM prenotazioni_corso c JOIN profile_data pd ON pd.user_id = c.user_id
   WHERE c.stato = 'presente' AND pd.persona_id IS NOT NULL
  UNION
  SELECT a.persona_id, a.slot_id, a.data_lezione
    FROM presenze_abbonati a
   WHERE a.stato = 'presente' AND a.persona_id IS NOT NULL
$f$;
COMMENT ON FUNCTION public._lezioni_fatte() IS 'Scarpette (sql/scarpette/01): lezioni fatte, una per persona + orario + data.';

CREATE FUNCTION public._lezioni_fatte_n(p_persona_id uuid)
RETURNS int
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT count(*)::int FROM (
    SELECT p.slot_id, p.data_lezione
      FROM prenotazioni_prima_lezione p JOIN lead_data ld ON ld.id = p.lead_id
     WHERE ld.persona_id = p_persona_id AND p.stato = 'fatto'
    UNION
    SELECT c.slot_id, c.data_lezione
      FROM prenotazioni_corso c JOIN profile_data pd ON pd.user_id = c.user_id
     WHERE pd.persona_id = p_persona_id AND c.stato = 'presente'
    UNION
    SELECT a.slot_id, a.data_lezione
      FROM presenze_abbonati a
     WHERE a.persona_id = p_persona_id AND a.stato = 'presente'
  ) x
$f$;
COMMENT ON FUNCTION public._lezioni_fatte_n(uuid) IS 'Scarpette (sql/scarpette/01): numero di lezioni fatte di una persona.';

-- c) a chi scrivere
CREATE FUNCTION public._scarpette_destinatario(p_persona_id uuid)
RETURNS TABLE(user_id uuid, via_genitore boolean, nome text, email text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  WITH figlio AS (
    SELECT EXISTS (SELECT 1 FROM lead_data ldf JOIN crm_relazioni r ON r.lead_figlio_id = ldf.id
                    WHERE ldf.persona_id = p_persona_id AND r.tipo_relazione = 'genitore_figlio')
        OR EXISTS (SELECT 1 FROM profile_data pd WHERE pd.persona_id = p_persona_id AND pd.tutore_user_id IS NOT NULL) AS minore
  ), tutore AS (
    SELECT pd.tutore_user_id AS user_id, pg.nome, pg.email
      FROM profile_data pd
      JOIN profile_data pdg ON pdg.user_id = pd.tutore_user_id
      JOIN persone pg ON pg.id = pdg.persona_id
     WHERE pd.persona_id = p_persona_id AND pd.tutore_user_id IS NOT NULL
     LIMIT 1
  ), genitore AS (
    SELECT pdg.user_id, pg.nome, pg.email
      FROM lead_data ldf
      JOIN crm_relazioni r ON r.lead_figlio_id = ldf.id AND r.tipo_relazione = 'genitore_figlio'
      JOIN lead_data ldg ON ldg.id = r.lead_genitore_id
      JOIN persone pg ON pg.id = ldg.persona_id
      LEFT JOIN profile_data pdg ON pdg.persona_id = pg.id
     WHERE ldf.persona_id = p_persona_id
     ORDER BY r.pagante DESC NULLS LAST, (pdg.user_id IS NOT NULL) DESC, (pg.email IS NOT NULL) DESC
     LIMIT 1
  ), proprio AS (
    SELECT pd.user_id, pe.nome, pe.email
      FROM profile_data pd JOIN persone pe ON pe.id = pd.persona_id
     WHERE pd.persona_id = p_persona_id AND pd.user_id IS NOT NULL
     LIMIT 1
  ), fonte AS (
    SELECT f.minore,
           CASE WHEN NOT f.minore THEN 'proprio' WHEN EXISTS (SELECT 1 FROM tutore) THEN 'tutore' ELSE 'genitore' END AS da
      FROM figlio f
  )
  SELECT CASE da WHEN 'proprio' THEN (SELECT user_id FROM proprio) WHEN 'tutore' THEN (SELECT user_id FROM tutore) ELSE (SELECT user_id FROM genitore) END,
         minore,
         CASE da WHEN 'proprio' THEN (SELECT nome FROM proprio) WHEN 'tutore' THEN (SELECT nome FROM tutore) ELSE (SELECT nome FROM genitore) END,
         nullif(trim(CASE da WHEN 'proprio' THEN (SELECT email FROM proprio) WHEN 'tutore' THEN (SELECT email FROM tutore) ELSE (SELECT email FROM genitore) END), '')
    FROM fonte
$f$;
COMMENT ON FUNCTION public._scarpette_destinatario(uuid) IS 'Scarpette (sql/scarpette/01): adulto → il suo account; minore → il genitore (tutore, poi genitore pagante); email per il genitore senza account.';

-- d) avviso alla terza lezione
CREATE FUNCTION public._scarpette_terza_lezione_avvisa()
RETURNS int
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE
  v_oggi    date := (now() AT TIME ZONE 'Europe/Rome')::date;
  v_quando  timestamptz := greatest(now(), (v_oggi + time '09:00') AT TIME ZONE 'Europe/Rome');
  rec       record;
  v_dest    record;
  v_istr    uuid[];
  v_nomi    text;
  v_u       uuid;
  v_presa   uuid;
  v_n       int := 0;
BEGIN
  FOR rec IN
    WITH l AS (SELECT * FROM _lezioni_fatte()),
    n AS (
      SELECT l.persona_id, count(*)::int AS fatte,
             (array_agg(l.data_lezione ORDER BY l.data_lezione, l.slot_id))[3] AS terza_data,
             (array_agg(l.slot_id      ORDER BY l.data_lezione, l.slot_id))[3] AS terza_slot
        FROM l GROUP BY l.persona_id
    )
    SELECT n.*, pe.nome, pe.cognome
      FROM n JOIN persone pe ON pe.id = n.persona_id
     WHERE n.fatte >= 3
       AND NOT EXISTS (SELECT 1 FROM scarpette_avvisi s WHERE s.persona_id = n.persona_id)
  LOOP
    -- oltre 3 senza avviso (presenze segnate in ritardo): il testo "ancora per la prossima" non sarebbe vero
    IF rec.fatte > 3 THEN
      INSERT INTO scarpette_avvisi (persona_id, esito, lezioni_fatte, terza_data, terza_slot_id, nota)
      VALUES (rec.persona_id, 'saltato', rec.fatte, rec.terza_data, rec.terza_slot,
              'Arrivato oltre 3 lezioni senza avviso (presenze segnate in ritardo): nessun messaggio.')
      ON CONFLICT (persona_id) DO NOTHING;
      CONTINUE;
    END IF;
    -- il giorno dopo la terza lezione
    CONTINUE WHEN rec.terza_data >= v_oggi;

    -- prima la riga del registro: se c'è già (giro parallelo) non si accoda niente
    INSERT INTO scarpette_avvisi (persona_id, esito, lezioni_fatte, terza_data, terza_slot_id)
    VALUES (rec.persona_id, 'avvisato', rec.fatte, rec.terza_data, rec.terza_slot)
    ON CONFLICT (persona_id) DO NOTHING
    RETURNING persona_id INTO v_presa;
    CONTINUE WHEN v_presa IS NULL;
    v_presa := NULL;

    -- chi ha tenuto la terza lezione: presenze dello staff, poi il piano dello slot, poi l'istruttore dello slot
    v_istr := NULL;
    IF rec.terza_slot IS NOT NULL THEN
      SELECT array_agg(DISTINCT i.user_id) INTO v_istr
        FROM impegni_staff i
       WHERE i.tipo = 'lezione' AND i.slot_id = rec.terza_slot AND i.data = rec.terza_data
         AND i.stato = 'presente' AND i.user_id IS NOT NULL;
      IF v_istr IS NULL THEN
        SELECT array_agg(DISTINCT s.user_id) INTO v_istr
          FROM slot_piano_staff s
         WHERE s.slot_id = rec.terza_slot AND s.ruolo = 'conduce' AND COALESCE(s.attivo, true) AND s.user_id IS NOT NULL;
      END IF;
      IF v_istr IS NULL THEN
        SELECT array_agg(DISTINCT u) INTO v_istr FROM (
          SELECT ist.user_id AS u FROM corsi_attivi_settimanali cas JOIN istruttori ist ON ist.id = cas.istruttore_id
           WHERE cas.id = rec.terza_slot AND ist.user_id IS NOT NULL
          UNION
          SELECT im.user_id FROM corsi_attivi_settimanali cas JOIN istruttori_membri im ON im.istruttore_id = cas.istruttore_id
           WHERE cas.id = rec.terza_slot AND im.user_id IS NOT NULL
        ) x;
      END IF;
    END IF;
    -- "Claudia e Mattia", "Mello": i nomi di battesimo dello staff
    SELECT regexp_replace(string_agg(nullif(trim(pr.nome), ''), ', ' ORDER BY pr.nome), ', ([^,]*)$', ' e \1')
      INTO v_nomi
      FROM profiles pr WHERE pr.user_id = ANY (COALESCE(v_istr, '{}'));

    SELECT * INTO v_dest FROM _scarpette_destinatario(rec.persona_id);
    -- con l'account: user_id (il Worker legge l'email da lì); genitore senza account: email nel payload
    IF v_dest.user_id IS NOT NULL OR (v_dest.via_genitore AND v_dest.email IS NOT NULL) THEN
      PERFORM registra_evento_notifica(
        'scarpette.terza_lezione', v_dest.user_id,
        CASE WHEN v_dest.via_genitore OR v_dest.user_id IS NULL THEN 'email' ELSE 'both' END,
        jsonb_build_object('ruolo', CASE WHEN v_dest.via_genitore THEN 'genitore' ELSE 'allievo' END,
                           'nome', v_dest.nome, 'nome_allievo', rec.nome, 'via_genitore', v_dest.via_genitore,
                           'persona_id', rec.persona_id, 'lezioni', rec.fatte, 'data_terza', rec.terza_data)
          || CASE WHEN v_dest.user_id IS NULL THEN jsonb_build_object('email', v_dest.email) ELSE '{}'::jsonb END
          || CASE WHEN v_nomi IS NOT NULL THEN jsonb_build_object('istruttore', v_nomi) ELSE '{}'::jsonb END,
        v_quando, 'scarpette.terza_lezione:' || rec.persona_id || ':famiglia');
    ELSE
      UPDATE scarpette_avvisi SET nota = 'Nessun account a cui scrivere: avvisati solo gli istruttori.'
       WHERE persona_id = rec.persona_id;
    END IF;

    IF v_istr IS NOT NULL THEN
      FOREACH v_u IN ARRAY v_istr LOOP
        PERFORM registra_evento_notifica(
          'scarpette.terza_lezione', v_u, 'push',
          jsonb_build_object('ruolo', 'istruttore', 'persona_id', rec.persona_id,
                             'nome_allievo', trim(rec.nome || ' ' || COALESCE(rec.cognome, '')),
                             'lezioni', rec.fatte, 'data_terza', rec.terza_data),
          v_quando, 'scarpette.terza_lezione:' || rec.persona_id || ':istruttore:' || v_u);
      END LOOP;
    END IF;
    v_n := v_n + 1;
  END LOOP;
  RETURN v_n;
END;
$f$;
COMMENT ON FUNCTION public._scarpette_terza_lezione_avvisa() IS
  'Scarpette (sql/scarpette/01): blocco 12 di cron_genera_eventi_mattutini. Il giorno dopo la terza lezione fatta: scarpette.terza_lezione alla famiglia (adulto mail+push, genitore mail) e push a chi ha tenuto la lezione. Una volta per persona (scarpette_avvisi).';

REVOKE EXECUTE ON FUNCTION public._lezioni_fatte()                   FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public._lezioni_fatte_n(uuid)             FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public._scarpette_destinatario(uuid)      FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public._scarpette_terza_lezione_avvisa()  FROM PUBLIC, anon, authenticated;

-- e) prima esecuzione: chi è già arrivato non riceve niente (elenco per gli istruttori: query in fondo)
INSERT INTO public.scarpette_avvisi (persona_id, esito, lezioni_fatte, terza_data, terza_slot_id, nota)
SELECT n.persona_id, 'gia_oltre', n.fatte, n.terza_data, n.terza_slot, 'Già oltre al via (11/12/2026).'
  FROM (SELECT l.persona_id, count(*)::int AS fatte,
               (array_agg(l.data_lezione ORDER BY l.data_lezione, l.slot_id))[3] AS terza_data,
               (array_agg(l.slot_id      ORDER BY l.data_lezione, l.slot_id))[3] AS terza_slot
          FROM public._lezioni_fatte() l GROUP BY l.persona_id) n
 WHERE n.fatte > 3
    OR (n.fatte = 3 AND n.terza_data < (now() AT TIME ZONE 'Europe/Rome')::date - 1)
ON CONFLICT (persona_id) DO NOTHING;

INSERT INTO public.scarpette_avvisi (persona_id, esito, lezioni_fatte, nota)
SELECT DISTINCT im.persona_id, 'gia_oltre', public._lezioni_fatte_n(im.persona_id),
       'Abbonamento iniziato prima del 23/11/2026: presenze segnate solo da quella data.'
  FROM public.iscrizioni_minori im
 WHERE im.data_inizio < date '2026-11-23' AND im.persona_id IS NOT NULL
ON CONFLICT (persona_id) DO NOTHING;

-- f) cron_genera_eventi_mattutini: frammenti esatti, ognuno deve comparire il numero di volte atteso
CREATE FUNCTION pg_temp.scarpette_patch(p_fn regprocedure, p_da text[], p_a text[], p_attese int[])
RETURNS void LANGUAGE plpgsql AS $f$
DECLARE
  v_def text := pg_get_functiondef(p_fn);
  v_n   int;
BEGIN
  FOR i IN 1 .. array_length(p_da, 1) LOOP
    v_n := (length(v_def) - length(replace(v_def, p_da[i], ''))) / length(p_da[i]);
    IF v_n <> p_attese[i] THEN
      RAISE EXCEPTION 'scarpette_patch %: frammento % trovato % volte (attese %): %', p_fn, i, v_n, p_attese[i], left(p_da[i], 80);
    END IF;
    v_def := replace(v_def, p_da[i], p_a[i]);
  END LOOP;
  EXECUTE v_def;
END;
$f$;

SELECT pg_temp.scarpette_patch('public.cron_genera_eventi_mattutini()'::regprocedure,
  ARRAY[
    -- 1. variabile del blocco 12
    E'  v_turni_scoperti   int := 0;  -- 11) sql/monitor/10\n',
    -- 2. blocco 1: lezioni fatte nel promemoria.lezione
    E'jsonb_build_object(''corso'', rec.corso, ''data'', v_oggi),\n        now(), ''promemoria.lezione:''',
    -- 3. blocco 4: lezioni fatte nel promemoria della Lezione Privata Bambini (le Prime Lezioni restano com'erano)
    E'                        END\n      ),\n      now(),\n      ''promemoria.prima_lezione:'' || rec.prenotazione_id',
    -- 4. blocco 12 prima del RETURN
    E'  RETURN jsonb_build_object(\n    ''eseguito_il'', now(),',
    -- 5. contatore nel risultato
    E'    ''turni_scoperti'', v_turni_scoperti\n  );'
  ],
  ARRAY[
    E'  v_turni_scoperti   int := 0;  -- 11) sql/monitor/10\n  v_scarpette        int := 0;  -- 12) sql/scarpette/01\n',
    E'jsonb_build_object(''corso'', rec.corso, ''data'', v_oggi, ''lezioni_fatte'', _lezioni_fatte_n(rec.persona_id)),\n        now(), ''promemoria.lezione:''',
    E'                        END\n      ) || CASE WHEN rec.tipo_corso = ''prima_lezione_privata''\n                THEN jsonb_build_object(''lezioni_fatte'', _lezioni_fatte_n(rec.persona_id)) ELSE ''{}''::jsonb END,\n      now(),\n      ''promemoria.prima_lezione:'' || rec.prenotazione_id',
    E'  -- 12) SCARPETTE ALLA TERZA LEZIONE (sql/scarpette/01, 11 dic 2026): il giorno dopo la terza lezione fatta,\n  --     scarpette.terza_lezione alla famiglia e a chi ha tenuto la lezione, una volta per persona (scarpette_avvisi).\n  --     Se fallisce, gli altri avvisi del giro partono lo stesso.\n  BEGIN\n    v_scarpette := _scarpette_terza_lezione_avvisa();\n  EXCEPTION WHEN OTHERS THEN\n    v_scarpette := -1;\n  END;\n\n  RETURN jsonb_build_object(\n    ''eseguito_il'', now(),',
    E'    ''turni_scoperti'', v_turni_scoperti,\n    ''scarpette_terza_lezione'', v_scarpette\n  );'
  ],
  ARRAY[1, 1, 1, 1, 1]);

-- controlli
DO $c$
DECLARE v_def text := pg_get_functiondef('public.cron_genera_eventi_mattutini()'::regprocedure);
BEGIN
  IF position('_scarpette_terza_lezione_avvisa()' IN v_def) = 0
     OR position('''lezioni_fatte'', _lezioni_fatte_n(rec.persona_id))' IN v_def) = 0
     OR position('''scarpette_terza_lezione'', v_scarpette' IN v_def) = 0 THEN
    RAISE EXCEPTION 'cron_genera_eventi_mattutini non aggiornata';
  END IF;
  IF (SELECT prosecdef FROM pg_proc WHERE oid = 'public.cron_genera_eventi_mattutini()'::regprocedure) IS NOT TRUE THEN
    RAISE EXCEPTION 'cron_genera_eventi_mattutini ha perso SECURITY DEFINER';
  END IF;
  -- al via nessuno è pronto per l'avviso (chi è a 3 con la terza ieri o oggi lo riceverebbe: si conta)
  RAISE NOTICE 'gia_oltre: %, avvisi che partirebbero ora: %',
    (SELECT count(*) FROM scarpette_avvisi WHERE esito = 'gia_oltre'),
    (SELECT count(*) FROM (SELECT persona_id, count(*) n FROM _lezioni_fatte() GROUP BY 1) x
      WHERE x.n = 3 AND NOT EXISTS (SELECT 1 FROM scarpette_avvisi s WHERE s.persona_id = x.persona_id));
END
$c$;

-- elenco per gli istruttori (chi è già oltre): nome, lezioni fatte, istruttore dell'ultima lezione
SELECT trim(pe.nome || ' ' || COALESCE(pe.cognome, '')) AS nome, s.lezioni_fatte, COALESCE(ist.nome, '—') AS istruttore, s.nota
  FROM scarpette_avvisi s
  JOIN persone pe ON pe.id = s.persona_id
  LEFT JOIN LATERAL (SELECT l.slot_id FROM _lezioni_fatte() l WHERE l.persona_id = s.persona_id
                      ORDER BY l.data_lezione DESC LIMIT 1) u ON true
  LEFT JOIN corsi_attivi_settimanali cas ON cas.id = u.slot_id
  LEFT JOIN istruttori ist ON ist.id = cas.istruttore_id
 WHERE s.esito = 'gia_oltre'
 ORDER BY ist.nome NULLS LAST, pe.nome;

ROLLBACK;
