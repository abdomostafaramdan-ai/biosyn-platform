-- Applied to production as 20261213133144 create_guest_applications.
-- A guest lecturer applies by uploading a short video explaining a topic, so the
-- team can judge how they teach. One row per person; staff reset it to 'draft'
-- to ask for another take.
create table if not exists public.guest_applications (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null references auth.users(id) on delete cascade,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  submitted_at  timestamptz,

  full_name     text not null,
  email         text not null,
  phone         text,
  affiliation   text,
  faculty       text,
  specialty     text,

  topic         text not null,
  topic_note    text,
  audience      text,

  bunny_video_id    text,
  bunny_library_id  text,
  video_url         text,
  uploaded          boolean not null default false,
  file_name         text,
  size_bytes        bigint,
  duration_seconds  integer,

  status        text not null default 'draft'
                check (status in ('draft','submitted','under_review','accepted','rejected')),
  style_rating  smallint check (style_rating between 1 and 5),
  review_note   text,
  reviewed_at   timestamptz,
  reviewed_by   uuid references auth.users(id) on delete set null,
  source        text,

  unique (user_id)
);

create index if not exists guest_applications_status_idx on public.guest_applications (status, created_at desc);
create index if not exists guest_applications_email_idx  on public.guest_applications (lower(email));

alter table public.guest_applications enable row level security;

create policy ga_owner_insert on public.guest_applications
  for insert with check (user_id = (select auth.uid()));

create policy ga_owner_read on public.guest_applications
  for select using (user_id = (select auth.uid()) or is_staff());

-- the applicant may edit only while it is still a draft
create policy ga_owner_update on public.guest_applications
  for update using (user_id = (select auth.uid()) and status = 'draft');

create policy ga_staff_update on public.guest_applications
  for update to authenticated using (is_staff()) with check (is_staff());

create policy ga_staff_delete on public.guest_applications
  for delete to authenticated using (is_admin());
