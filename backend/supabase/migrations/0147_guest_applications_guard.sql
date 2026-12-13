-- Applied to production as 20261213133209 guard_guest_applications_review_fields.
-- Row-level security cannot protect single columns, so these triggers do:
-- an applicant can only move draft -> submitted and never touch the review fields;
-- staff changes stamp who decided and when.
create or replace function public.guest_applications_guard()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if is_staff() then
    if new.status is distinct from old.status
       or new.style_rating is distinct from old.style_rating
       or new.review_note is distinct from old.review_note then
      new.reviewed_at := now();
      new.reviewed_by := auth.uid();
    end if;
    new.updated_at := now();
    return new;
  end if;

  if new.status is distinct from old.status
     and not (old.status = 'draft' and new.status = 'submitted') then
    raise exception 'you cannot change the status of your application';
  end if;

  new.style_rating := old.style_rating;
  new.review_note  := old.review_note;
  new.reviewed_at  := old.reviewed_at;
  new.reviewed_by  := old.reviewed_by;
  new.user_id      := old.user_id;
  new.created_at   := old.created_at;
  if new.status = 'submitted' and old.status = 'draft' then
    new.submitted_at := now();
  end if;
  new.updated_at := now();
  return new;
end $$;

create trigger guest_applications_guard_tg
  before update on public.guest_applications
  for each row execute function public.guest_applications_guard();

create or replace function public.guest_applications_insert_guard()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not is_staff() then
    new.status := 'draft';
    new.style_rating := null; new.review_note := null;
    new.reviewed_at := null;  new.reviewed_by := null;
    new.submitted_at := null; new.uploaded := false;
    new.bunny_video_id := null; new.bunny_library_id := null;
  end if;
  return new;
end $$;

create trigger guest_applications_insert_guard_tg
  before insert on public.guest_applications
  for each row execute function public.guest_applications_insert_guard();
