-- Instructor sign-up: a teaching demo video (3 minutes max) next to the CV, so the team can judge how the
-- applicant explains a topic. It replaces the separate "guest lecturer" track (0146/0147), which is removed:
-- the video belongs to the normal "create an account as an instructor" form, not to its own application.
--
-- The video goes from the browser straight to Bunny Stream through bunny-upload `create_signup_demo`, which
-- works before the account exists and records every slot it issues in signup_demos. The request only cites
-- a video id found there, as 'bunny:<library>/<video>' in the payload; the admin request view plays it.

-- 1) remove the guest lecturer track (no rows were ever filed)
drop table if exists public.guest_applications;
drop function if exists public.guest_applications_guard();
drop function if exists public.guest_applications_insert_guard();

-- 2) demo video slots issued by bunny-upload (service role only: RLS on, no policies)
create table if not exists public.signup_demos (
  video_id    text primary key,
  library_id  text not null,
  ip          text,
  created_at  timestamptz not null default now()
);
alter table public.signup_demos enable row level security;

create or replace function public.instructor_demo_ok(p_ref text) returns boolean
language sql stable security definer set search_path = public as $$
  select p_ref ~ '^[0-9]{1,12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     and exists (select 1 from signup_demos d where d.library_id = split_part(p_ref, '/', 1) and d.video_id = split_part(p_ref, '/', 2));
$$;
revoke all on function public.instructor_demo_ok(text) from public, anon, authenticated;

-- 3) email sign-up: metadata `demo_video` = '<library>/<video>' is added to the request when valid.
--    A missing video does not block the request (the form requires it; a failed upload should not lose the CV).
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path to 'public' as $function$
declare
  v_ref uuid; m jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  v_phone text := nullif(left(regexp_replace(coalesce(m->>'phone',''), '[^0-9+]', '', 'g'), 20), '');
  v_wa text := coalesce(nullif(left(regexp_replace(coalesce(m->>'whatsapp',''), '[^0-9+]', '', 'g'), 20), ''), v_phone);
  v_name text := left(coalesce(nullif(m->>'full_name',''), m->>'name', ''), 120);
  v_kind text := case when m->>'teach' = 'interactive' then 'instructor_interactive' else 'instructor_recorded' end;
  v_docs text := m->>'docs';
  v_demo text := m->>'demo_video';
begin
  select id into v_ref from profiles where ref_code = upper(btrim(coalesce(m->>'ref','')));
  insert into profiles (id, full_name, referred_by, phone, whatsapp, country)
  values (new.id, v_name, v_ref, v_phone, v_wa, nullif(upper(left(coalesce(m->>'country',''), 2)), ''));
  if m->>'account_type' = 'instructor' and public.instructor_docs_ok(coalesce(v_docs, '')) then
    begin
      insert into requests (type, user_id, name, email, phone, payload)
      values (v_kind::request_type, new.id, coalesce(nullif(v_name,''), new.email), new.email, v_phone,
        jsonb_strip_nulls(jsonb_build_object(
          'المصدر', 'تسجيل حساب جديد كمحاضر',
          'التخصص', nullif(left(btrim(coalesce(m->>'specialty','')), 200), ''),
          'نوع التعاون', case when v_kind = 'instructor_interactive' then 'دورة تفاعلية (مباشرة)' else 'دورة مسجلة' end,
          'رقم الهاتف', v_phone, 'رقم الواتساب', v_wa,
          'السيرة الذاتية والشهادات', 'file:' || v_docs,
          'فيديو الشرح (3 دقائق)', case when public.instructor_demo_ok(coalesce(v_demo, '')) then 'bunny:' || v_demo end)));
    exception when others then
      raise warning 'instructor request not filed for %: %', new.id, sqlerrm;
    end;
  end if;
  return new;
end $function$;

-- 4) Google sign-up: same, through apply_instructor (now with the video)
drop function if exists public.apply_instructor(text, text, text);
create or replace function public.apply_instructor(p_specialty text, p_teach text, p_docs text, p_video text default null)
returns boolean language plpgsql security definer set search_path to 'public' as $function$
declare p profiles%rowtype; v_kind text := case when p_teach = 'interactive' then 'instructor_interactive' else 'instructor_recorded' end; v_email text;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  if not public.instructor_docs_ok(coalesce(p_docs, '')) then raise exception 'cv_required'; end if;
  select * into p from profiles where id = auth.uid();
  if p.role <> 'student' then return false; end if;
  if exists (select 1 from requests where user_id = auth.uid() and type::text like 'instructor%' and status::text in ('new','in_review')) then return false; end if;
  select email into v_email from auth.users where id = auth.uid();
  insert into requests (type, user_id, name, email, phone, payload)
  values (v_kind::request_type, auth.uid(), coalesce(nullif(p.full_name,''), v_email), v_email, p.phone,
    jsonb_strip_nulls(jsonb_build_object('المصدر', 'تسجيل حساب جديد كمحاضر (جوجل)',
      'التخصص', nullif(left(btrim(coalesce(p_specialty,'')), 200), ''),
      'نوع التعاون', case when v_kind = 'instructor_interactive' then 'دورة تفاعلية (مباشرة)' else 'دورة مسجلة' end,
      'رقم الهاتف', p.phone, 'رقم الواتساب', p.whatsapp,
      'السيرة الذاتية والشهادات', 'file:' || p_docs,
      'فيديو الشرح (3 دقائق)', case when public.instructor_demo_ok(coalesce(p_video, '')) then 'bunny:' || p_video end)));
  return true;
end $function$;
revoke all on function public.apply_instructor(text, text, text, text) from public, anon;
grant execute on function public.apply_instructor(text, text, text, text) to authenticated;
