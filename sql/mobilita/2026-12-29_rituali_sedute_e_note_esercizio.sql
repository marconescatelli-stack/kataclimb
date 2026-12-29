-- Rituali a corpo libero: diario per le parti nuove e note per esercizio.
-- Applicata in PRODUZIONE il 29 dic 2026 su richiesta di Marco ("perché l'equilibrio non si dovrebbe segnare sul diario? … la persona potesse lasciare un commento su ogni esercizio … quanto sono riuscito a tenerla"; poi: "questo era solo per l'equilibrio").
-- Migrazione Supabase: rituali_sedute_parti_e_note_esercizio.
-- Scelta: solo tabelle NUOVE. mobilita_sessioni (diario della parte inferiore) non è toccata: cambiare la sua chiave avrebbe rotto la scrittura dalla pagina già online.

-- 1) Diario delle sedute per parte superiore ed equilibrio: una riga per persona, giorno e parte.
create table if not exists public.rituali_sedute (
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  giorno date not null,
  parte text not null check (parte in ('superiore','equilibrio')),
  seduta text check (seduta in ('A','B','C')),
  fatta boolean not null default false,
  sens text check (sens in ('troppo facile','giusta','troppo difficile')),
  nota text check (char_length(nota) <= 500),
  aggiornato_il timestamptz not null default now(),
  primary key (user_id, giorno, parte)
);
alter table public.rituali_sedute enable row level security;
revoke all on public.rituali_sedute from anon;
revoke all on public.rituali_sedute from authenticated;
grant select, insert, update on public.rituali_sedute to authenticated;
create policy rituali_sedute_mie_leggo on public.rituali_sedute for select to authenticated using (user_id = auth.uid() or public.is_staff());
create policy rituali_sedute_mie_inserisco on public.rituali_sedute for insert to authenticated with check (user_id = auth.uid());
create policy rituali_sedute_mie_aggiorno on public.rituali_sedute for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

-- 2) Nota per ogni esercizio (usata solo dall'Equilibrio): com'è andato, quanti secondi tenuto, commento.
create table if not exists public.rituali_note_esercizio (
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  giorno date not null,
  parte text not null check (parte in ('inferiore','superiore','equilibrio')),
  seduta text not null check (seduta in ('A','B','C')),
  esercizio text not null check (char_length(esercizio) between 2 and 80),
  lato text not null default '' check (lato in ('','destra','sinistra')),
  come text check (come in ('facile','giusto','difficile')),
  tenuta_s integer check (tenuta_s between 0 and 600),
  commento text check (char_length(commento) <= 300),
  aggiornato_il timestamptz not null default now(),
  primary key (user_id, giorno, parte, seduta, esercizio, lato)
);
alter table public.rituali_note_esercizio enable row level security;
revoke all on public.rituali_note_esercizio from anon;
revoke all on public.rituali_note_esercizio from authenticated;
grant select, insert, update on public.rituali_note_esercizio to authenticated;
-- le legge chi le ha scritte e il creator; nessun altro
create policy rituali_note_mie_leggo on public.rituali_note_esercizio for select to authenticated using (user_id = auth.uid() or public._is_creator());
create policy rituali_note_mie_inserisco on public.rituali_note_esercizio for insert to authenticated with check (user_id = auth.uid());
create policy rituali_note_mie_aggiorno on public.rituali_note_esercizio for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create index if not exists rituali_note_esercizio_persona on public.rituali_note_esercizio (user_id, parte, esercizio, giorno desc);
