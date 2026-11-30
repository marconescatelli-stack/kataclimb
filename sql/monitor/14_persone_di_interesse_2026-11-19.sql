-- ═══════════════════════════════════════════════════════════════════════════
-- PERSONE DI INTERESSE — lista fissa per i monitor (decisione di Marco, 19 nov 2026)
-- Nata dal caso Chicca Savino: "può fare corda, ma solo con un monitor presente
-- in sala". Sono le persone su cui chi è in sala deve stare attento (sicurezza).
-- Lista corta, sempre visibile allo staff su Oggi (pannello del turno e
-- "Chi segui stasera?"). La vede solo lo staff, mai l'allievo.
-- L'avviso "è entrata in sala adesso" (notifica) è un passo successivo, sopra
-- questa stessa lista.
-- Da applicare al DB di produzione (migrazione persone_di_interesse_2026_11_19)
-- PRIMA di mettere online oggi.html v2.67. Senza, la pagina non mostra nulla
-- e niente si rompe.
-- ═══════════════════════════════════════════════════════════════════════════

CREATE TABLE IF NOT EXISTS public.persone_interesse (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  persona_id   uuid NOT NULL REFERENCES public.persone(id),
  attenzione   text NOT NULL CHECK (length(trim(attenzione)) >= 5),
  creato_da    uuid,
  created_at   timestamptz NOT NULL DEFAULT now(),
  ritirato_at  timestamptz,          -- mai cancellata: si ritira e resta la traccia
  ritirato_da  uuid
);
CREATE UNIQUE INDEX IF NOT EXISTS persone_interesse_attive_uq
  ON public.persone_interesse (persona_id) WHERE ritirato_at IS NULL;

ALTER TABLE public.persone_interesse ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS persone_interesse_staff_select ON public.persone_interesse;
CREATE POLICY persone_interesse_staff_select ON public.persone_interesse
  FOR SELECT TO authenticated USING (is_staff());
REVOKE ALL ON public.persone_interesse FROM anon;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.persone_interesse FROM authenticated;
GRANT SELECT ON public.persone_interesse TO authenticated;

-- Lettura per lo staff: l'elenco attivo, con nome mostrato e foto di riconoscimento.
CREATE OR REPLACE FUNCTION public.persone_di_interesse()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $f$
  SELECT CASE WHEN auth.uid() IS NULL OR NOT is_staff() THEN '[]'::jsonb ELSE coalesce(jsonb_agg(jsonb_build_object(
    'persona_id', pe.id, 'nome', pe.nome, 'cognome', pe.cognome,
    'foto_path', pe.foto_riconoscimento_path, 'attenzione', pi.attenzione
  ) ORDER BY pe.nome, pe.cognome), '[]'::jsonb) END
  FROM persone_interesse pi JOIN persone pe ON pe.id = pi.persona_id
  WHERE pi.ritirato_at IS NULL;
$f$;
REVOKE ALL ON FUNCTION public.persone_di_interesse() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.persone_di_interesse() TO authenticated;

-- Primo elenco: le righe con le persone e le note di attenzione NON stanno in questo file.
-- Il repo è pubblico: i dati delle persone restano solo nel database (decisione di Marco, 30 nov 2026).
-- L'elenco è stato caricato nel database il 30 nov 2026 (7 persone, dalle note di Marco del 19 nov).
-- Per aggiungere o ritirare una persona si lavora dal database, mai da qui.
