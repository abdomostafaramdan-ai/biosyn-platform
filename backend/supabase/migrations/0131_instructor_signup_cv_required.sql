-- Instructor sign-up: CV + certificates (one file) are now mandatory.
-- Email sign-up: the file is uploaded first and its path travels in user metadata `docs`; without a valid uploaded
-- file the account is still created but no instructor request is filed.
-- Google sign-up: the account exists already; the request is filed only through apply_instructor(...) with the file.
update storage.buckets set file_size_limit = 10485760 where id = 'applications';

create or replace function public.instructor_docs_ok(p_path text) returns boolean
language sql stable security definer set search_path = public, storage as $$
  select p_path ~ '^applications/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[a-z0-9._-]{1,60}$'
     and exists (select 1 from storage.objects o where o.bucket_id = 'applications' and o.name = substr(p_path, 14));
$$;
revoke all on function public.instructor_docs_ok(text) from public, anon, authenticated;

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path to 'public' as $function$
declare
  v_ref uuid; m jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  v_phone text := nullif(left(regexp_replace(coalesce(m->>'phone',''), '[^0-9+]', '', 'g'), 20), '');
  v_wa text := coalesce(nullif(left(regexp_replace(coalesce(m->>'whatsapp',''), '[^0-9+]', '', 'g'), 20), ''), v_phone);
  v_name text := left(coalesce(nullif(m->>'full_name',''), m->>'name', ''), 120);
  v_kind text := case when m->>'teach' = 'interactive' then 'instructor_interactive' else 'instructor_recorded' end;
  v_docs text := m->>'docs';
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
          'السيرة الذاتية والشهادات', 'file:' || v_docs)));
    exception when others then
      raise warning 'instructor request not filed for %: %', new.id, sqlerrm;
    end;
  end if;
  return new;
end $function$;

create or replace function public.apply_instructor(p_specialty text, p_teach text, p_docs text)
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
      'السيرة الذاتية والشهادات', 'file:' || p_docs)));
  return true;
end $function$;
revoke all on function public.apply_instructor(text, text, text) from public, anon;
grant execute on function public.apply_instructor(text, text, text) to authenticated;

-- the old call (no file) no longer files a request
create or replace function public.apply_as_instructor(p_specialty text, p_teach text default 'recorded')
returns boolean language plpgsql security definer set search_path to 'public' as $function$
begin
  raise exception 'cv_required';
end $function$;
