-- ════════════════════════════════════════════════════════════════════════════════════
-- sql/questionario/01_questionario_genitori.sql   (Marco, 12 dic 2026 — Master v5.10 §4)
-- QUESTIONARIO DOPO LA PRIMA LEZIONE: VERSIONE PER IL GENITORE
--
-- Dalla v3.13 del Worker notifiche la mail del questionario dei minori arriva al genitore, ma la pagina
-- questionario-prima.html (v1.0) è scritta per l'adulto che ha arrampicato e in fondo propone il Corso Open
-- KataClimb. La pagina v1.1 mostra la versione per il genitore quando il contesto dice minore = true.
--
-- a) get_questionario_prima_context: al JSON si AGGIUNGONO (niente tolto)
--      minore        boolean  = _scarpette_destinatario(persona).via_genitore
--      fascia        'bambino' | 'ragazzo' da lead_data.fascia, solo se minore (altrimenti NULL)
--      nome_genitore _scarpette_destinatario(persona).nome; NULL se vuoto, "Famiglia" o "Genitore"
--    Nessuna email, nessun telefono, nessun cognome: la funzione è aperta ad anon.
-- b) salva_questionario_prima, firma invariata. Se la persona è un minore:
--      - offerta.open NON si accoda mai (neanche se il bambino ha un account);
--      - questionario.compilato.staff: nel payload in più minore true, fascia, nome_genitore,
--        telefono_genitore (_referente_notifica_famiglia), domande_genitore (= risposta g5);
--        vuole_proposta c'era già. Canale 'both' (il Worker v3.14 manda la mail a creator e segreteria).
--      - risposta: proposta_accodata false, e segreteria_avvisata true quando il genitore ha detto sì.
--    Per gli adulti tutto come oggi (stesso testo, stessa offerta.open, stesso invio istantaneo).
--
-- Sostituzioni a frammenti esatti con conteggio atteso (verificati in sola lettura il 12/12/2026 sui corpi
-- live letti con pg_get_functiondef); il resto delle due funzioni resta VERBATIM. CREATE OR REPLACE tiene i
-- GRANT ad anon (controllati alla fine).
--
-- NON LANCIARE da Claude Code. Finisce con ROLLBACK: per applicarlo togliere l'ultima riga e mettere COMMIT.
-- Ordine al "vai": PRIMA questo SQL, POI il Worker kataclimb-notifiche v3.14, POI la pagina v1.1.
-- (Tra SQL e Worker: un questionario di un minore consegnato in quei minuti arriva al Worker v3.13, che fa
--  la push di sempre, ignorando i campi nuovi. Nessun errore, nessuna Open.)
-- Prova con dati finti: 02 (dopo questo, ROLLBACK).
-- ════════════════════════════════════════════════════════════════════════════════════
BEGIN;

CREATE FUNCTION pg_temp.patch_q01(p_fn regprocedure, p_da text[], p_a text[], p_attese int[])
RETURNS void LANGUAGE plpgsql AS $f$
DECLARE
  v_def text := pg_get_functiondef(p_fn);
  v_n   int;
BEGIN
  FOR i IN 1 .. array_length(p_da, 1) LOOP
    v_n := (length(v_def) - length(replace(v_def, p_da[i], ''))) / length(p_da[i]);
    IF v_n <> p_attese[i] THEN
      RAISE EXCEPTION 'patch_q01 %: frammento % trovato % volte (attese %): %', p_fn, i, v_n, p_attese[i], left(p_da[i], 80);
    END IF;
    v_def := replace(v_def, p_da[i], p_a[i]);
  END LOOP;
  EXECUTE v_def;
END;
$f$;

-- a) get_questionario_prima_context
SELECT pg_temp.patch_q01('public.get_questionario_prima_context(uuid)'::regprocedure,
  ARRAY[
    -- 1. variabili
    $da$  v_nome text; v_data date; v_fatto boolean;$da$,
    -- 2. persona e fascia nella stessa lettura
    $da$  SELECT pe.nome, ppl.data_lezione, (qv.id IS NOT NULL)$da$,
    $da$    INTO v_nome, v_data, v_fatto$da$,
    -- 3. minore e nome del genitore, prima del RETURN
    $da$  RETURN jsonb_build_object('valida', true, 'nome', v_nome,$da$,
    -- 4. chiavi nuove in coda
    $da$'gia_compilato', COALESCE(v_fatto,false));$da$
  ],
  ARRAY[
    $a$  v_nome text; v_data date; v_fatto boolean;
  v_persona uuid; v_fascia text; v_minore boolean; v_nome_gen text;  -- 01 questionario genitori$a$,
    $a$  SELECT pe.nome, ppl.data_lezione, (qv.id IS NOT NULL), ld.persona_id, ld.fascia$a$,
    $a$    INTO v_nome, v_data, v_fatto, v_persona, v_fascia$a$,
    $a$  -- 01 questionario genitori (12 dic 2026): versione per il genitore se minore.
  -- Niente email, telefono o cognome nel JSON: questa funzione la chiama anon.
  SELECT COALESCE(s.via_genitore, false),
         CASE WHEN s.via_genitore AND nullif(trim(s.nome), '') IS NOT NULL
                   AND lower(trim(s.nome)) NOT IN ('famiglia', 'genitore')
              THEN trim(s.nome) END
    INTO v_minore, v_nome_gen
    FROM _scarpette_destinatario(v_persona) s;
  v_minore := COALESCE(v_minore, false);
  RETURN jsonb_build_object('valida', true, 'nome', v_nome,$a$,
    $a$'gia_compilato', COALESCE(v_fatto,false),
                            'minore', v_minore,
                            'fascia', CASE WHEN v_minore AND v_fascia IN ('bambino', 'ragazzo') THEN v_fascia END,
                            'nome_genitore', v_nome_gen);$a$
  ],
  ARRAY[1, 1, 1, 1, 1]);

-- b) salva_questionario_prima
SELECT pg_temp.patch_q01('public.salva_questionario_prima(uuid, jsonb, boolean, boolean)'::regprocedure,
  ARRAY[
    -- 1. variabili
    $da$  v_url text; v_key text;$da$,
    -- 2. fascia nella stessa lettura
    $da$  SELECT ld.persona_id, pd.user_id, pe.nome, pe.cognome, ppl.data_lezione$da$,
    $da$    INTO v_persona_id, v_user_id, v_nome, v_cognome, v_data$da$,
    -- 3. minore? prima dell'offerta.open, che per i minori non parte mai
    $da$  IF COALESCE(p_vuole_proposta,false) AND v_user_id IS NOT NULL THEN$da$,
    -- 4. canale dell'avviso staff
    $da$  VALUES ('questionario.compilato.staff', NULL, 'push',$da$,
    -- 5. payload dell'avviso staff
    $da$'consenso', COALESCE(p_consenso,false)),$da$,
    -- 6. risposta alla pagina
    $da$  RETURN jsonb_build_object('ok', true, 'proposta_accodata', COALESCE(p_vuole_proposta,false));$da$
  ],
  ARRAY[
    $a$  v_url text; v_key text;
  v_minore boolean := false; v_fascia text; v_nome_gen text; v_tel_gen text;  -- 01 questionario genitori$a$,
    $a$  SELECT ld.persona_id, pd.user_id, pe.nome, pe.cognome, ppl.data_lezione, ld.fascia$a$,
    $a$    INTO v_persona_id, v_user_id, v_nome, v_cognome, v_data, v_fascia$a$,
    $a$  -- 01 questionario genitori (12 dic 2026): minore → ha risposto il genitore.
  -- Mai offerta.open; se dice sì lo contatta la segreteria su WhatsApp (avviso staff qui sotto).
  SELECT COALESCE(s.via_genitore, false),
         CASE WHEN s.via_genitore AND nullif(trim(s.nome), '') IS NOT NULL
                   AND lower(trim(s.nome)) NOT IN ('famiglia', 'genitore')
              THEN trim(s.nome) END
    INTO v_minore, v_nome_gen
    FROM _scarpette_destinatario(v_persona_id) s;
  v_minore := COALESCE(v_minore, false);
  IF v_minore THEN
    SELECT f.telefono_genitore INTO v_tel_gen FROM _referente_notifica_famiglia(v_persona_id) f;
    IF v_fascia IS NULL OR v_fascia NOT IN ('bambino', 'ragazzo') THEN v_fascia := NULL; END IF;
  END IF;

  IF NOT v_minore AND COALESCE(p_vuole_proposta,false) AND v_user_id IS NOT NULL THEN$a$,
    $a$  VALUES ('questionario.compilato.staff', NULL, CASE WHEN v_minore THEN 'both' ELSE 'push' END,$a$,
    $a$'consenso', COALESCE(p_consenso,false))
          || CASE WHEN v_minore THEN
               jsonb_build_object('minore', true,
                                  'fascia', v_fascia,
                                  'nome_genitore', v_nome_gen,
                                  'telefono_genitore', nullif(trim(v_tel_gen), ''),
                                  'domande_genitore', nullif(trim(COALESCE(p_risposte->>'g5', '')), ''))
             ELSE '{}'::jsonb END,$a$,
    $a$  IF v_minore THEN
    RETURN jsonb_build_object('ok', true, 'proposta_accodata', false)
        || CASE WHEN COALESCE(p_vuole_proposta,false)
                THEN jsonb_build_object('segreteria_avvisata', true) ELSE '{}'::jsonb END;
  END IF;
  RETURN jsonb_build_object('ok', true, 'proposta_accodata', COALESCE(p_vuole_proposta,false));$a$
  ],
  ARRAY[1, 1, 1, 1, 1, 1, 1]);

-- controlli: GRANT ad anon ancora lì, corpi nuovi al loro posto
DO $c$
BEGIN
  IF NOT has_function_privilege('anon', 'public.get_questionario_prima_context(uuid)', 'EXECUTE')
     OR NOT has_function_privilege('anon', 'public.salva_questionario_prima(uuid, jsonb, boolean, boolean)', 'EXECUTE') THEN
    RAISE EXCEPTION '01: anon ha perso EXECUTE su una delle due funzioni';
  END IF;
  IF position('nome_genitore' IN pg_get_functiondef('public.get_questionario_prima_context(uuid)'::regprocedure)) = 0
     OR position('segreteria_avvisata' IN pg_get_functiondef('public.salva_questionario_prima(uuid, jsonb, boolean, boolean)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '01: sostituzioni non applicate';
  END IF;
  RAISE NOTICE '01 OK: contesto e salvataggio con la versione per il genitore; GRANT ad anon invariati';
END $c$;

COMMENT ON FUNCTION public.get_questionario_prima_context(uuid) IS
  'Contesto della pagina questionario-prima.html (anon). Dal 12/12/2026 (sql/questionario/01) anche minore, fascia, nome_genitore (NULL se vuoto, Famiglia o Genitore). Mai email, telefono o cognome.';
COMMENT ON FUNCTION public.salva_questionario_prima(uuid, jsonb, boolean, boolean) IS
  'Consegna del questionario dopo la Prima Lezione (anon). Adulti: offerta.open se sì e account. Minori (sql/questionario/01, 12/12/2026): mai offerta.open, avviso staff con genitore, telefono e domanda g5; segreteria_avvisata se sì.';

ROLLBACK;
