-- APPLICATA al database il 26 dic 2026 col via di Marco.
-- Parla di te · Il tuo perché: le domande del percorso nel Profilo. Tabella NUOVA, solo aggiunta.
-- Ogni risposta è una riga nuova con la sua data: non si aggiorna e non si cancella.
-- La persona legge e scrive le sue; in lettura anche tutto lo staff, segreteria compresa (is_staff).
create table if not exists public.percorso_risposte (
  id bigint generated always as identity primary key,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  domanda text not null check (domanda in ('perche_accademia','perche_corso','perche_figlio','cosa_cerchi','cosa_trovato','a_chi_consiglieresti','per_cosa_funziona')),
  testo text check (char_length(testo) <= 2000),
  saltata boolean not null default false,
  creato_il timestamptz not null default now(),
  check (saltata or char_length(coalesce(testo,'')) >= 1)
);
create index if not exists percorso_risposte_user_idx on public.percorso_risposte (user_id, creato_il desc);
alter table public.percorso_risposte enable row level security;
create policy percorso_risposte_leggo on public.percorso_risposte
  for select to authenticated using (user_id = auth.uid() or public.is_staff());
create policy percorso_risposte_scrivo on public.percorso_risposte
  for insert to authenticated with check (user_id = auth.uid());
revoke all on public.percorso_risposte from anon;
grant select, insert on public.percorso_risposte to authenticated;
