-- APPLICATA al database il 26 dic 2026 col via di Marco.
-- Mobilità bacino ed anche — diario e feedback degli allievi (Marco, 26 dic 2026:
-- "la memoria deve essere sul portale"). Tabella NUOVA, solo aggiunta: non tocca niente di esistente.
-- Una riga per persona e per giorno. Ognuno legge e scrive solo le sue righe; lo staff le legge tutte.
create table if not exists public.mobilita_sessioni (
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  giorno date not null,
  fatta boolean not null default false,
  seduta text check (seduta in ('A','B','C')),
  sens text check (sens in ('troppo facile','giusta','troppo difficile')),
  nota text check (char_length(nota) <= 500),
  aggiornato_il timestamptz not null default now(),
  primary key (user_id, giorno)
);
alter table public.mobilita_sessioni enable row level security;
create policy mobilita_sessioni_mie_leggo on public.mobilita_sessioni
  for select to authenticated using (user_id = auth.uid() or public.is_staff());
create policy mobilita_sessioni_mie_inserisco on public.mobilita_sessioni
  for insert to authenticated with check (user_id = auth.uid());
create policy mobilita_sessioni_mie_aggiorno on public.mobilita_sessioni
  for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
revoke all on public.mobilita_sessioni from anon;
grant select, insert, update on public.mobilita_sessioni to authenticated;
