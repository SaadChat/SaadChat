-- Run this in Supabase > SQL Editor.
-- 1) The PUBLIC bucket "chat-images" holds photos AND voice messages.
--    (If you already created it in Phase 1, this just updates it.)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'chat-images', 'chat-images', true, 52428800,
  array['image/jpeg', 'image/png', 'image/webp', 'audio/mp4', 'audio/aac', 'audio/mpeg',
        'video/mp4', 'video/quicktime', 'video/3gpp', 'video/webm']
)
on conflict (id) do update
  set public = true,
      file_size_limit = 52428800,
      allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp', 'audio/mp4', 'audio/aac', 'audio/mpeg',
                                 'video/mp4', 'video/quicktime', 'video/3gpp', 'video/webm'];

-- 2) Lets the app (using the anon key) upload files into that bucket only.
--    Skip this statement if the policy already exists from Phase 1.
do $$
begin
  if not exists (
    select 1 from pg_policies
    where schemaname = 'storage' and tablename = 'objects'
      and policyname = 'SaadChat apps can upload images'
  ) then
    create policy "SaadChat apps can upload images"
    on storage.objects for insert to anon, authenticated
    with check (bucket_id = 'chat-images');
  end if;
end $$;


-- Phase 6: documents of ANY type (PDF, ZIP, ...): accept every file type, up to 50 MB.
update storage.buckets set file_size_limit = 52428800, allowed_mime_types = null where id = 'chat-images';
