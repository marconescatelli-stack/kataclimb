-- Rituali a corpo libero: foto della misura (giorno zero e ogni due settimane).
-- Marco, 26 dic 2026: caricarle è facoltativo, come i video dei Kata; le vedono la persona e lo staff che segue lo studio.
-- APPLICATA in produzione il 26 dic 2026 (migrazione mobilita_foto_bucket).
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('mobilita', 'mobilita', false, 3145728, array['image/jpeg'])
on conflict (id) do nothing;

create policy mobilita_self_select on storage.objects for select to authenticated
  using (bucket_id = 'mobilita' and (storage.foldername(name))[1] = (auth.uid())::text);
create policy mobilita_self_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'mobilita' and (storage.foldername(name))[1] = (auth.uid())::text);
create policy mobilita_self_update on storage.objects for update to authenticated
  using (bucket_id = 'mobilita' and (storage.foldername(name))[1] = (auth.uid())::text)
  with check (bucket_id = 'mobilita' and (storage.foldername(name))[1] = (auth.uid())::text);
create policy mobilita_self_delete on storage.objects for delete to authenticated
  using (bucket_id = 'mobilita' and (storage.foldername(name))[1] = (auth.uid())::text);
create policy mobilita_staff_select on storage.objects for select to authenticated
  using (bucket_id = 'mobilita' and is_staff());

-- AGGIORNAMENTO dello stesso giorno (migrazione mobilita_foto_solo_creator, APPLICATA): Marco ha deciso che le foto
-- le vedono solo la persona e il creator, non tutto lo staff. La regola mobilita_staff_select qui sopra non esiste più.
drop policy if exists mobilita_staff_select on storage.objects;
create policy mobilita_creator_select on storage.objects for select to authenticated
  using (bucket_id = 'mobilita' and public._is_creator());
