-- ════════════════════════════════════════════════════════════════════════════════════
-- sql/scarpette/05_promemoria_minori_email_genitore_2026-12-12.sql   (Marco, 12 dic 2026)
-- MINORI CON ACCOUNT PROPRIO E GENITORE SENZA ACCOUNT: LE NOTIFICHE ARRIVANO AL GENITORE PER EMAIL
--
-- Dopo lo 03 restano 16 minori con un account proprio (creato dal checkout dei minori) e un genitore che non
-- ha un account nel portale: _referente_notifica sceglie l'account del bambino (via_genitore false), che non
-- ha email (tranne un caso), e promemoria, questionario, "come arrivare" e "lezione spostata" non arrivano a nessuno.
--
-- La strada è quella di promemoria.festa e scarpette.terza_lezione: user_id NULL, email e nome del genitore
-- nel payload, canale email, via_genitore true. Il Worker (kataclimb-notifiche v3.13) manda la mail a
-- payload.email quando user_id è NULL. Niente push (non c'è account).
--
-- a) NUOVA funzione gemella _referente_notifica_famiglia(persona): stesse colonne di _referente_notifica
--    + email_genitore. _referente_notifica NON cambia (la usano altri).
--    Cambia solo quando: la persona è un minore, _referente_notifica dà il suo account (non il genitore),
--    nessun genitore ha un account e il genitore ha un'email in scheda (_scarpette_destinatario).
--    Allora: user_id NULL, via_genitore true, nome_genitore = il genitore, email_genitore = la sua email.
--    In tutti gli altri casi restituisce esattamente _referente_notifica con email_genitore NULL:
--    chi ha un genitore con account (i 26 dello 03) e gli adulti non cambiano.
--    I minori senza nessun account (né loro né il genitore) restano come prima: saltati. Molti hanno come
--    nome del genitore "Famiglia" o "Genitore": una mail "Ciao Famiglia" non va mandata.
-- b) cron_genera_eventi_mattutini, blocchi 4 (promemoria.prima_lezione), 6 (questionario.prima_lezione) e
--    7 (come_arrivare.prima_lezione): la gemella al posto di _referente_notifica, salto solo se non c'è né
--    account né email, canale 'email' quando user_id è NULL, 'email' nel payload solo se c'è.
-- c) tg_prima_lezione_spostata (prima_lezione.spostata): stessa regola.
-- Sostituzioni a frammenti esatti, ognuno trovato una volta sola (verificato in sola lettura il 12/12/2026);
-- il resto delle due funzioni resta com'è. Dedup invariato (chiavi per prenotazione): nessun doppione.
--
-- NON LANCIARE da Claude Code. Finisce con ROLLBACK: per applicarlo togliere l'ultima riga e mettere COMMIT.
-- Ordine: PRIMA il Worker kataclimb-notifiche v3.13 (sa leggere payload.email per questi eventi), POI questo.
-- Prova con dati finti: 06 (dopo questo, ROLLBACK).
-- ════════════════════════════════════════════════════════════════════════════════════
BEGIN;

-- a) la funzione gemella
CREATE FUNCTION public._referente_notifica_famiglia(p_persona_id uuid)
RETURNS TABLE(user_id uuid, via_genitore boolean, nome_genitore text, telefono_genitore text, email_genitore text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  WITH r AS (SELECT * FROM _referente_notifica(p_persona_id)),
       s AS (SELECT * FROM _scarpette_destinatario(p_persona_id)),
       x AS (
         SELECT r.*, s.nome AS s_nome, s.email AS s_email,
                (s.via_genitore                                 -- minore
                 AND r.user_id IS NOT NULL                      -- oggi va al suo account...
                 AND NOT COALESCE(r.via_genitore, false)        -- ...e non al genitore
                 AND s.user_id IS NULL                          -- nessun genitore con account
                 AND s.email IS NOT NULL) AS famiglia           -- il genitore ha un'email in scheda
           FROM r CROSS JOIN s
       )
  SELECT CASE WHEN famiglia THEN NULL ELSE x.user_id END,
         CASE WHEN famiglia THEN true ELSE x.via_genitore END,
         CASE WHEN famiglia THEN x.s_nome ELSE x.nome_genitore END,
         x.telefono_genitore,
         CASE WHEN famiglia THEN x.s_email END
    FROM x;
$f$;
REVOKE EXECUTE ON FUNCTION public._referente_notifica_famiglia(uuid) FROM PUBLIC, anon, authenticated;
COMMENT ON FUNCTION public._referente_notifica_famiglia(uuid) IS
  'Come _referente_notifica + email_genitore (sql/scarpette/05, 12 dic 2026): minore con account proprio e nessun genitore con account → user_id NULL, via_genitore true, nome ed email del genitore (mail da payload.email). Altrimenti identica a _referente_notifica.';

-- sostituzione a frammenti esatti (come nello 01)
CREATE FUNCTION pg_temp.patch_05(p_fn regprocedure, p_da text[], p_a text[], p_attese int[])
RETURNS void LANGUAGE plpgsql AS $f$
DECLARE
  v_def text := pg_get_functiondef(p_fn);
  v_n   int;
BEGIN
  FOR i IN 1 .. array_length(p_da, 1) LOOP
    v_n := (length(v_def) - length(replace(v_def, p_da[i], ''))) / length(p_da[i]);
    IF v_n <> p_attese[i] THEN
      RAISE EXCEPTION 'patch_05 %: frammento % trovato % volte (attese %): %', p_fn, i, v_n, p_attese[i], left(p_da[i], 80);
    END IF;
    v_def := replace(v_def, p_da[i], p_a[i]);
  END LOOP;
  EXECUTE v_def;
END;
$f$;

-- b) cron_genera_eventi_mattutini, blocchi 4, 6 e 7
SELECT pg_temp.patch_05('public.cron_genera_eventi_mattutini()'::regprocedure,
  ARRAY[
    -- 1. blocco 4: destinatario
    E'    SELECT * INTO v_dest FROM _referente_notifica(rec.persona_id);\n    IF v_dest.user_id IS NULL THEN\n      v_prima_saltati := v_prima_saltati + 1;',
    -- 2. blocco 4: canale ed email
    E'      ''promemoria.prima_lezione'', v_dest.user_id, ''both'',\n      jsonb_build_object(',
    -- 3. blocco 6: destinatario, canale ed email
    E'    SELECT * INTO v_dest FROM _referente_notifica(rec.persona_id);\n    IF v_dest.user_id IS NULL THEN\n      CONTINUE;\n    END IF;\n    IF v_dest.via_genitore THEN v_via_genitore := v_via_genitore + 1; END IF;\n\n    PERFORM registra_evento_notifica(\n      ''questionario.prima_lezione'', v_dest.user_id, ''both'',\n      jsonb_build_object(',
    -- 4. blocco 7: destinatario
    E'    SELECT * INTO v_dest FROM _referente_notifica(rec.persona_id);\n    IF v_dest.user_id IS NULL THEN\n      v_arrivo_saltati := v_arrivo_saltati + 1;',
    -- 5. blocco 7: canale ed email
    E'      ''come_arrivare.prima_lezione'', v_dest.user_id, ''both'',\n      jsonb_build_object('
  ],
  ARRAY[
    E'    SELECT * INTO v_dest FROM _referente_notifica_famiglia(rec.persona_id);  -- sql/scarpette/05\n    IF v_dest.user_id IS NULL AND v_dest.email_genitore IS NULL THEN\n      v_prima_saltati := v_prima_saltati + 1;',
    E'      ''promemoria.prima_lezione'', v_dest.user_id, CASE WHEN v_dest.user_id IS NULL THEN ''email'' ELSE ''both'' END,\n      jsonb_strip_nulls(jsonb_build_object(''email'', v_dest.email_genitore)) || jsonb_build_object(',
    E'    SELECT * INTO v_dest FROM _referente_notifica_famiglia(rec.persona_id);  -- sql/scarpette/05\n    IF v_dest.user_id IS NULL AND v_dest.email_genitore IS NULL THEN\n      CONTINUE;\n    END IF;\n    IF v_dest.via_genitore THEN v_via_genitore := v_via_genitore + 1; END IF;\n\n    PERFORM registra_evento_notifica(\n      ''questionario.prima_lezione'', v_dest.user_id, CASE WHEN v_dest.user_id IS NULL THEN ''email'' ELSE ''both'' END,\n      jsonb_strip_nulls(jsonb_build_object(''email'', v_dest.email_genitore)) || jsonb_build_object(',
    E'    SELECT * INTO v_dest FROM _referente_notifica_famiglia(rec.persona_id);  -- sql/scarpette/05\n    IF v_dest.user_id IS NULL AND v_dest.email_genitore IS NULL THEN\n      v_arrivo_saltati := v_arrivo_saltati + 1;',
    E'      ''come_arrivare.prima_lezione'', v_dest.user_id, CASE WHEN v_dest.user_id IS NULL THEN ''email'' ELSE ''both'' END,\n      jsonb_strip_nulls(jsonb_build_object(''email'', v_dest.email_genitore)) || jsonb_build_object('
  ],
  ARRAY[1, 1, 1, 1, 1]);

-- c) tg_prima_lezione_spostata
SELECT pg_temp.patch_05('public.tg_prima_lezione_spostata()'::regprocedure,
  ARRAY[
    E'    SELECT * INTO v_dest FROM _referente_notifica(v_persona_id);\n\n    IF v_dest.user_id IS NULL THEN',
    E'      ''prima_lezione.spostata'',\n      v_dest.user_id,\n      ''both'',\n      jsonb_build_object('
  ],
  ARRAY[
    E'    SELECT * INTO v_dest FROM _referente_notifica_famiglia(v_persona_id);  -- sql/scarpette/05\n\n    IF v_dest.user_id IS NULL AND v_dest.email_genitore IS NULL THEN',
    E'      ''prima_lezione.spostata'',\n      v_dest.user_id,\n      CASE WHEN v_dest.user_id IS NULL THEN ''email'' ELSE ''both'' END,\n      jsonb_strip_nulls(jsonb_build_object(''email'', v_dest.email_genitore)) || jsonb_build_object('
  ],
  ARRAY[1, 1]);

-- controlli
DO $c$
DECLARE
  v_cron text := pg_get_functiondef('public.cron_genera_eventi_mattutini()'::regprocedure);
  v_trg  text := pg_get_functiondef('public.tg_prima_lezione_spostata()'::regprocedure);
  v_cambiano int; v_adulti int; v_con_account int;
BEGIN
  IF (length(v_cron) - length(replace(v_cron, '_referente_notifica_famiglia(', ''))) / length('_referente_notifica_famiglia(') <> 3
     OR (length(v_trg) - length(replace(v_trg, '_referente_notifica_famiglia(', ''))) / length('_referente_notifica_famiglia(') <> 1 THEN
    RAISE EXCEPTION 'cron o trigger non aggiornati';
  END IF;
  IF (SELECT bool_and(prosecdef) FROM pg_proc
       WHERE oid IN ('public.cron_genera_eventi_mattutini()'::regprocedure, 'public.tg_prima_lezione_spostata()'::regprocedure,
                     'public._referente_notifica_famiglia(uuid)'::regprocedure)) IS NOT TRUE THEN
    RAISE EXCEPTION 'una funzione ha perso SECURITY DEFINER';
  END IF;

  -- confronto con _referente_notifica su tutte le persone con account o relazione
  WITH tutti AS (
    SELECT persona_id FROM profile_data WHERE persona_id IS NOT NULL
    UNION SELECT ld.persona_id FROM lead_data ld JOIN crm_relazioni r ON r.lead_figlio_id = ld.id
  ), cfr AS (
    SELECT t.persona_id, a.user_id AS prima, a.via_genitore AS prima_via, b.user_id AS dopo, b.email_genitore
      FROM tutti t
      CROSS JOIN LATERAL public._referente_notifica(t.persona_id) a
      CROSS JOIN LATERAL public._referente_notifica_famiglia(t.persona_id) b
  )
  SELECT count(*) FILTER (WHERE prima IS DISTINCT FROM dopo OR email_genitore IS NOT NULL),
         count(*) FILTER (WHERE (prima IS DISTINCT FROM dopo OR email_genitore IS NOT NULL)
                          AND NOT EXISTS (SELECT 1 FROM _scarpette_destinatario(cfr.persona_id) s WHERE s.via_genitore)),
         count(*) FILTER (WHERE (prima IS DISTINCT FROM dopo OR email_genitore IS NOT NULL) AND prima_via)
    INTO v_cambiano, v_adulti, v_con_account FROM cfr;
  RAISE NOTICE '_referente_notifica_famiglia: % minori passano alla mail del genitore (attesi 16); adulti cambiati: %; con genitore con account cambiati: %',
    v_cambiano, v_adulti, v_con_account;
  IF v_adulti > 0 OR v_con_account > 0 THEN
    RAISE EXCEPTION 'cambierebbe anche chi non deve: fermo tutto';
  END IF;
END
$c$;

ROLLBACK;
