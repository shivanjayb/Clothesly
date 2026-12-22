-- Photos people take of their own clothes. Private: each person has a folder
-- named after their user id, and only they can see, add or delete what's in it.
-- `clothes.image_url` holds the path of the photo, or a web link for a library photo.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('clothes', 'clothes', false, 1048576, array['image/jpeg'])
on conflict (id) do nothing;

create policy "Users can view own clothes photos" on storage.objects
  for select to authenticated
  using (bucket_id = 'clothes' and (storage.foldername(name))[1] = (select auth.uid())::text);

create policy "Users can add own clothes photos" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'clothes' and (storage.foldername(name))[1] = (select auth.uid())::text);

create policy "Users can delete own clothes photos" on storage.objects
  for delete to authenticated
  using (bucket_id = 'clothes' and (storage.foldername(name))[1] = (select auth.uid())::text);
