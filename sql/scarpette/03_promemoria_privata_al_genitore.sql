-- ════════════════════════════════════════════════════════════════════════════════════
-- sql/scarpette/03_promemoria_privata_al_genitore.sql   (Marco, 11 dic 2026)
-- I PROMEMORIA DEI MINORI VANNO AL GENITORE, NON ALL'ACCOUNT DEL BAMBINO
--
-- Il difetto: _referente_notifica(persona) sceglie PRIMA l'account della persona stessa. Dal checkout dei
-- minori (stripe-worker, provisionaProfiloFiglio) ogni bambino ha un suo account nel portale, sotto il
-- genitore (profile_data.tutore_user_id) e senza email. Così le notifiche finivano al bambino: la mail
-- non partiva (nessuna email) e la push andava a un account che nessuno apre.
-- Visto sul DB l'11/12/2026 (sola lettura): 42 minori con account proprio, 41 senza email; finiti
-- all'account del bambino 47 promemoria.prima_lezione, 43 questionario.prima_lezione,
-- 5 come_arrivare.prima_lezione (tutti "mandato", cioè persi in silenzio) e 3 prima_lezione.spostata (errore).
--
-- La correzione: stessa logica di _scarpette_destinatario (sql/scarpette/01).
--   - minore = relazione genitore_figlio in crm_relazioni, oppure profile_data.tutore_user_id;
--   - minore → il genitore con account: prima il tutore (tutore_user_id), poi il genitore della relazione
--     (pagante prima, con account prima). via_genitore = true, nome e telefono di QUEL genitore;
--   - minore senza nessun genitore con account → il suo account, se c'è (via_genitore = false), come prima:
--     un ragazzo con account proprio e genitore senza account non perde le notifiche;
--   - adulto → il suo account, come prima. nome_genitore/telefono_genitore restano quelli del genitore della
--     relazione, come prima (servono a prima_lezione.oggi.staff e promemoria.privata.istruttore).
-- Firma e colonne invariate (user_id, via_genitore, nome_genitore, telefono_genitore): i chiamanti non cambiano.
--
-- CHI USA _referente_notifica (cambia il destinatario solo per i minori con account proprio e un genitore con account):
--   cron_genera_eventi_mattutini
--     blocco 4  promemoria.prima_lezione     → al genitore (Prima Lezione Bambini/Ragazzi e Lezione Privata Bambini)
--     blocco 6  questionario.prima_lezione   → al genitore
--     blocco 7  come_arrivare.prima_lezione  → al genitore
--     blocco 5  prima_lezione.oggi.staff     → destinatario invariato (staff); il telefono del genitore è
--               quello del tutore se c'è
--     blocco 9  promemoria.privata.istruttore → destinatario invariato (chi conduce); nome e telefono del
--               genitore = il tutore se c'è
--   tg_prima_lezione_spostata
--     prima_lezione.spostata                 → al genitore (Prima Lezione Bambini/Ragazzi e Lezione Privata Bambini)
-- Gli altri eventi del cron (promemoria.lezione, ultima_lezione.*, offerta.advance, promemoria.prenota, feste)
-- non usano questa funzione.
--
-- NON LANCIARE da Claude Code. Finisce con ROLLBACK: per applicarlo togliere l'ultima riga e mettere COMMIT.
-- La prova con dati finti è nel file 04 (da lanciare dopo questo, finisce anche lei con ROLLBACK).
-- ════════════════════════════════════════════════════════════════════════════════════
BEGIN;

-- copia della versione di prima, solo per il confronto qui sotto (sparisce a fine sessione)
CREATE FUNCTION pg_temp.referente_prima(p_persona_id uuid)
RETURNS TABLE(user_id uuid, via_genitore boolean, nome_genitore text, telefono_genitore text)
LANGUAGE sql STABLE SET search_path TO 'public' AS $f$
  WITH proprio AS (
    SELECT pd.user_id FROM profile_data pd WHERE pd.persona_id = p_persona_id AND pd.user_id IS NOT NULL LIMIT 1
  ), genitore AS (
    SELECT pdg.user_id, pg.nome, pg.telefono
    FROM lead_data ldf
    JOIN crm_relazioni r ON r.lead_figlio_id = ldf.id
    JOIN lead_data ldg ON ldg.id = r.lead_genitore_id
    JOIN persone pg ON pg.id = ldg.persona_id
    LEFT JOIN profile_data pdg ON pdg.persona_id = pg.id
    WHERE ldf.persona_id = p_persona_id
    ORDER BY r.pagante DESC NULLS LAST, (pdg.user_id IS NOT NULL) DESC
    LIMIT 1
  )
  SELECT COALESCE((SELECT user_id FROM proprio), (SELECT user_id FROM genitore)),
         (SELECT user_id FROM proprio) IS NULL AND (SELECT user_id FROM genitore) IS NOT NULL,
         (SELECT nome FROM genitore),
         (SELECT telefono FROM genitore);
$f$;

CREATE OR REPLACE FUNCTION public._referente_notifica(p_persona_id uuid)
RETURNS TABLE(user_id uuid, via_genitore boolean, nome_genitore text, telefono_genitore text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  WITH figlio AS (
    SELECT EXISTS (SELECT 1 FROM lead_data ldf JOIN crm_relazioni r ON r.lead_figlio_id = ldf.id
                    WHERE ldf.persona_id = p_persona_id AND r.tipo_relazione = 'genitore_figlio')
        OR EXISTS (SELECT 1 FROM profile_data pd WHERE pd.persona_id = p_persona_id AND pd.tutore_user_id IS NOT NULL) AS minore
  ), proprio AS (
    SELECT pd.user_id FROM profile_data pd WHERE pd.persona_id = p_persona_id AND pd.user_id IS NOT NULL LIMIT 1
  ), tutore AS (
    -- il genitore sotto cui sta il profilo del bambino (checkout dei minori)
    SELECT pd.tutore_user_id AS user_id, pg.nome, pg.telefono
      FROM profile_data pd
      JOIN profile_data pdg ON pdg.user_id = pd.tutore_user_id
      JOIN persone pg ON pg.id = pdg.persona_id
     WHERE pd.persona_id = p_persona_id AND pd.tutore_user_id IS NOT NULL
     LIMIT 1
  ), genitore AS (
    -- come prima: relazione del lead (qualsiasi tipo, come la versione precedente), pagante prima, con account prima
    SELECT pdg.user_id, pg.nome, pg.telefono
      FROM lead_data ldf
      JOIN crm_relazioni r ON r.lead_figlio_id = ldf.id
      JOIN lead_data ldg ON ldg.id = r.lead_genitore_id
      JOIN persone pg ON pg.id = ldg.persona_id
      LEFT JOIN profile_data pdg ON pdg.persona_id = pg.id
     WHERE ldf.persona_id = p_persona_id
     ORDER BY r.pagante DESC NULLS LAST, (pdg.user_id IS NOT NULL) DESC
     LIMIT 1
  ), scelta AS (
    SELECT CASE
             WHEN f.minore AND EXISTS (SELECT 1 FROM tutore)                                       THEN 'tutore'
             WHEN f.minore AND EXISTS (SELECT 1 FROM genitore WHERE genitore.user_id IS NOT NULL) THEN 'genitore'
             WHEN EXISTS (SELECT 1 FROM proprio)                                                   THEN 'proprio'
             WHEN EXISTS (SELECT 1 FROM genitore WHERE genitore.user_id IS NOT NULL)               THEN 'genitore'
             ELSE 'nessuno'
           END AS da
      FROM figlio f
  )
  SELECT CASE s.da WHEN 'tutore'   THEN (SELECT user_id FROM tutore)
                   WHEN 'genitore' THEN (SELECT user_id FROM genitore)
                   WHEN 'proprio'  THEN (SELECT user_id FROM proprio) END,
         s.da IN ('tutore', 'genitore'),
         CASE WHEN s.da = 'tutore' THEN (SELECT nome FROM tutore)     ELSE (SELECT nome FROM genitore)     END,
         CASE WHEN s.da = 'tutore' THEN (SELECT telefono FROM tutore) ELSE (SELECT telefono FROM genitore) END
    FROM scelta s;
$f$;
COMMENT ON FUNCTION public._referente_notifica(uuid) IS
  'A chi mandare le notifiche di una persona (sql/scarpette/03, 11 dic 2026): minore (relazione genitore_figlio o tutore) → il genitore con account (tutore, poi genitore pagante); senza genitore con account → il suo account; adulto → il suo account. Prima sceglieva sempre l''account proprio, anche per i bambini senza email.';

-- confronto prima/dopo su tutte le persone con account o relazione
DO $c$
DECLARE v_cambiati int; v_persi int; v_adulti int;
BEGIN
  WITH tutti AS (
    SELECT persona_id FROM profile_data WHERE persona_id IS NOT NULL
    UNION SELECT ld.persona_id FROM lead_data ld JOIN crm_relazioni r ON r.lead_figlio_id = ld.id
  ), cfr AS (
    SELECT t.persona_id, a.user_id AS prima, b.user_id AS dopo, b.via_genitore
      FROM tutti t
      CROSS JOIN LATERAL pg_temp.referente_prima(t.persona_id) a
      CROSS JOIN LATERAL public._referente_notifica(t.persona_id) b
  )
  SELECT count(*) FILTER (WHERE prima IS DISTINCT FROM dopo),
         count(*) FILTER (WHERE prima IS NOT NULL AND dopo IS NULL),
         count(*) FILTER (WHERE prima IS DISTINCT FROM dopo AND NOT via_genitore)
    INTO v_cambiati, v_persi, v_adulti FROM cfr;
  RAISE NOTICE '_referente_notifica: destinatario cambiato per % persone (tutte verso il genitore: % no), destinatario perso per %',
    v_cambiati, v_adulti, v_persi;
  IF v_persi > 0 THEN RAISE EXCEPTION 'qualcuno resterebbe senza destinatario (%): fermo tutto', v_persi; END IF;
  IF v_adulti > 0 THEN RAISE EXCEPTION 'qualcuno cambierebbe destinatario senza passare al genitore (%): fermo tutto', v_adulti; END IF;
  IF (SELECT prosecdef FROM pg_proc WHERE oid = 'public._referente_notifica(uuid)'::regprocedure) IS NOT TRUE THEN
    RAISE EXCEPTION '_referente_notifica ha perso SECURITY DEFINER';
  END IF;
END
$c$;

ROLLBACK;
