-- APPLICATA al database il 26 dic 2026 col via di Marco.
-- Dì la tua: idee e segnalazioni di allievi e genitori dal portale. Tabella NUOVA, solo aggiunta.
-- Ognuno legge le sue e ne scrive di nuove; il creator le legge tutte e le può segnare lette.
create table if not exists public.segnalazioni_portale (
  id bigint generated always as identity primary key,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  tipo text not null check (tipo in ('idea','non_trovo','non_capisco')),
  testo text not null check (char_length(testo) between 1 and 2000),
  pagina text check (char_length(pagina) <= 60),
  letta boolean not null default false,
  creato_il timestamptz not null default now()
);
alter table public.segnalazioni_portale enable row level security;
create policy segnalazioni_portale_leggo on public.segnalazioni_portale
  for select to authenticated using (user_id = auth.uid() or public._is_creator());
create policy segnalazioni_portale_scrivo on public.segnalazioni_portale
  for insert to authenticated with check (user_id = auth.uid() and letta = false);
create policy segnalazioni_portale_creator_segna on public.segnalazioni_portale
  for update to authenticated using (public._is_creator()) with check (public._is_creator());
revoke all on public.segnalazioni_portale from anon;
grant select, insert, update on public.segnalazioni_portale to authenticated;
