-- Source-only private progress-photo foundation. Review and deploy separately;
-- this file is never executed by application startup or automated tests.

create table if not exists public.progress_photos (
  id uuid primary key,
  owner_user_id uuid not null references auth.users(id) on delete cascade,
  storage_object_path text not null unique,
  capture_date date not null,
  mime_type text not null
    constraint progress_photos_mime_supported
    check (mime_type in ('image/jpeg', 'image/png', 'image/webp')),
  file_size_bytes integer not null
    constraint progress_photos_file_size_range
    check (file_size_bytes between 1 and 10485760),
  image_width integer,
  image_height integer,
  note text
    constraint progress_photos_note_length
    check (note is null or char_length(note) <= 1000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint progress_photos_dimensions_pair
    check ((image_width is null and image_height is null) or
           (image_width is not null and image_height is not null and
            image_width between 1 and 100000 and
            image_height between 1 and 100000)),
  constraint progress_photos_storage_path_owner_id
    check (storage_object_path ~
      ('^' || owner_user_id::text || '/' || id::text || '[.]' ||
       case mime_type
         when 'image/jpeg' then 'jpe?g'
         when 'image/png' then 'png'
         when 'image/webp' then 'webp'
       end || '$'))
);

create index if not exists progress_photos_owner_date_idx
  on public.progress_photos(owner_user_id, capture_date, id);

drop trigger if exists progress_photos_set_updated_at
  on public.progress_photos;
create trigger progress_photos_set_updated_at
before update on public.progress_photos
for each row execute function public.fittrack_set_updated_at();

alter table public.progress_photos enable row level security;
revoke all on table public.progress_photos from public, anon;
grant select, insert, update, delete on table public.progress_photos
  to authenticated;
drop policy if exists progress_photos_owner_access
  on public.progress_photos;
create policy progress_photos_owner_access
on public.progress_photos for all to authenticated
using ((select auth.uid()) = owner_user_id)
with check ((select auth.uid()) = owner_user_id);

-- Provision one private bucket. Re-running this file keeps the bucket private
-- and maintains the application's upload-size/MIME restrictions.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'progress-photos',
  'progress-photos',
  false,
  10485760,
  array['image/jpeg', 'image/png', 'image/webp']::text[]
)
on conflict (id) do update
set name = excluded.name,
    public = false,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists progress_photos_storage_select_owner
  on storage.objects;
create policy progress_photos_storage_select_owner
on storage.objects for select to authenticated
using (
  bucket_id = 'progress-photos'
  and (storage.foldername(name))[1] = (select auth.uid())::text
  and array_length(storage.foldername(name), 1) = 1
  and name ~ ('^' || (select auth.uid())::text ||
    '/[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}[.](jpe?g|png|webp)$')
);

drop policy if exists progress_photos_storage_insert_owner
  on storage.objects;
create policy progress_photos_storage_insert_owner
on storage.objects for insert to authenticated
with check (
  bucket_id = 'progress-photos'
  and (storage.foldername(name))[1] = (select auth.uid())::text
  and array_length(storage.foldername(name), 1) = 1
  and name ~ ('^' || (select auth.uid())::text ||
    '/[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}[.](jpe?g|png|webp)$')
);

drop policy if exists progress_photos_storage_update_owner
  on storage.objects;
create policy progress_photos_storage_update_owner
on storage.objects for update to authenticated
using (
  bucket_id = 'progress-photos'
  and (storage.foldername(name))[1] = (select auth.uid())::text
  and array_length(storage.foldername(name), 1) = 1
  and name ~ ('^' || (select auth.uid())::text ||
    '/[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}[.](jpe?g|png|webp)$')
)
with check (
  bucket_id = 'progress-photos'
  and (storage.foldername(name))[1] = (select auth.uid())::text
  and array_length(storage.foldername(name), 1) = 1
  and name ~ ('^' || (select auth.uid())::text ||
    '/[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}[.](jpe?g|png|webp)$')
);

drop policy if exists progress_photos_storage_delete_owner
  on storage.objects;
create policy progress_photos_storage_delete_owner
on storage.objects for delete to authenticated
using (
  bucket_id = 'progress-photos'
  and (storage.foldername(name))[1] = (select auth.uid())::text
  and array_length(storage.foldername(name), 1) = 1
  and name ~ ('^' || (select auth.uid())::text ||
    '/[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}[.](jpg|png|webp)$')
);
