-- Owner's request 2026-12-24: programme certificates need a student account and show in the student's dashboard.
-- Email sign-ups confirm their address first, so the claim travels in the sign-up metadata (cert_key, cert_name) and the
-- certificate is issued by a trigger the moment the address is confirmed. Signed-in students use the RPC.
-- Rollback: drop trigger zz_event_certificate on auth.users, drop the new functions, re-run 0173's event_certificate_claim.
alter table public.event_certificates add column if not exists user_id uuid references public.profiles(id) on delete set null;
create unique index if not exists event_certificates_user_uk on public.event_certificates (program_id, user_id) where user_id is not null;
create index if not exists event_certificates_user_idx on public.event_certificates (user_id);
update public.event_certificates e set user_id = u.id from auth.users u where e.user_id is null and lower(u.email) = e.email and u.email_confirmed_at is not null;

drop function if exists public.event_certificate_claim(text, text, text, text);

create or replace function public.issue_event_certificate(p_user uuid, p_key text, p_name text, p_phone text, p_ip text) returns json
language plpgsql security definer set search_path to 'public' as $$
declare
  p event_programs; c event_certificates; a record; v_email text; v_banned timestamptz;
  v_name text := btrim(regexp_replace(coalesce(p_name, ''), '\s+', ' ', 'g'));
  v_phone text := regexp_replace(translate(coalesce(p_phone, ''), '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹', '01234567890123456789'), '[^0-9+]', '', 'g');
  v_dig text;
begin
  v_phone := case when v_phone ~ '^01[0-9]{9}$' then '+2' || v_phone when v_phone ~ '^00' then '+' || substr(v_phone, 3) when v_phone ~ '^201[0-9]{9}$' then '+' || v_phone else v_phone end;
  v_dig := regexp_replace(v_phone, '\D', '', 'g');
  select lower(u.email), pr.banned_at into v_email, v_banned from auth.users u join profiles pr on pr.id = u.id where u.id = p_user and u.email_confirmed_at is not null;
  if v_email is null or v_banned is not null then raise exception 'login required'; end if;
  select * into p from event_programs where key = btrim(p_key) for update;
  if p.id is null then raise exception 'invalid link'; end if;

  select * into c from event_certificates where program_id = p.id and (user_id = p_user or email = v_email) order by (user_id = p_user) desc nulls last limit 1;
  if c.id is not null then
    if c.revoked then raise exception 'certificate revoked'; end if;
    if c.user_id is null then update event_certificates set user_id = p_user where id = c.id; end if;
    return json_build_object('state', 'exists', 'code', c.code, 'name', c.holder_name);
  end if;

  if length(v_name) < 5 or length(v_name) > 60 or v_name !~ '\S \S' or v_name ~ '[<>{}0-9@/]' then raise exception 'bad name'; end if;
  if v_phone !~ '^\+[0-9]{8,15}$' then raise exception 'bad phone'; end if;
  if not p.open or (select count(*) from event_certificates where program_id = p.id) >= p.max_claims then raise exception 'registration closed'; end if;

  insert into event_certificates (program_id, user_id, code, holder_name, email, phone, ip, on_list)
  values (p.id, p_user, p.code_prefix || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8)), v_name, v_email, v_phone, p_ip,
          p.known_note is not null and exists (select 1 from legacy_users l where l.note = p.known_note
            and (lower(btrim(l.email)) = v_email or right(regexp_replace(coalesce(l.phone, ''), '\D', '', 'g'), 8) = right(v_dig, 8))))
  returning * into c;
  update profiles set phone = coalesce(nullif(btrim(phone), ''), v_phone), whatsapp = coalesce(nullif(btrim(whatsapp), ''), v_phone)
   where id = p_user and (nullif(btrim(coalesce(phone, '')), '') is null or nullif(btrim(coalesce(whatsapp, '')), '') is null);
  perform mail_event_certificate(c, p.title, 'cert:ev:' || c.id);
  perform notify_user(p_user, 'n:cert:' || c.id, 'success', 'شهادتك جاهزة 🎓', 'صدرت شهادة إتمام ' || p.title || '. يمكنك عرضها وتحميلها الآن.', 'certificate.html?c=' || c.code);
  for a in select id from profiles where role = 'admin' and id <> p_user loop
    perform notify_user(a.id, 'n:evc:' || c.id, 'info', 'شهادة جديدة: ' || p.title, 'أصدر ' || c.holder_name || ' شهادته.', 'admin.html#eventcerts');
  end loop;
  return json_build_object('state', 'new', 'code', c.code, 'name', c.holder_name);
end $$;

create or replace function public.event_certificate_claim(p_key text, p_name text, p_phone text) returns json
language plpgsql security definer set search_path to 'public' as $$
begin
  if auth.uid() is null then raise exception 'login required'; end if;
  if ip_blocked() or not chat_hit('ecc:' || auth.uid(), 40) then raise exception 'too many requests'; end if;
  return issue_event_certificate(auth.uid(), p_key, p_name, p_phone, client_ip());
end $$;

create or replace function public.my_event_certificates() returns json
language sql stable security definer set search_path to 'public' as $$
  select coalesce(json_agg(json_build_object('code', e.code, 'holder_name', e.holder_name, 'title', g.title, 'issued_at', g.issue_date) order by g.issue_date desc), '[]')
    from event_certificates e join event_programs g on g.id = e.program_id where e.user_id = auth.uid() and not e.revoked;
$$;

create or replace function public.trg_event_certificate() returns trigger
language plpgsql security definer set search_path to 'public' as $$
begin
  if new.email_confirmed_at is null or nullif(new.raw_user_meta_data->>'cert_key', '') is null then return new; end if;
  if tg_op = 'UPDATE' and old.email_confirmed_at is not null then return new; end if;
  begin
    perform issue_event_certificate(new.id, new.raw_user_meta_data->>'cert_key', new.raw_user_meta_data->>'cert_name', new.raw_user_meta_data->>'phone', null);
  exception when others then raise warning 'event certificate not issued for %: %', new.id, sqlerrm;   -- never block a sign-up
  end;
  return new;
end $$;
drop trigger if exists zz_event_certificate on auth.users;
create trigger zz_event_certificate after insert or update of email_confirmed_at on auth.users for each row execute function public.trg_event_certificate();

create or replace function public.mail_event_certificate(c public.event_certificates, p_title text, p_key text) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  perform enqueue_email(p_key, c.email, 'تهانينا! صدرت شهادتك من Biosyn Eg 🎓',
    email_html('صدرت شهادتك 🎓', array[
      'مرحبًا <b>' || esc_html(c.holder_name) || '</b>،',
      'نهنئك على إتمام <b dir="ltr">' || esc_html(p_title) || '</b>، ويسعدنا إبلاغك بصدور شهادة الإتمام الخاصة بك.',
      'يمكنك عرض الشهادة وتحميلها بصيغة PDF من الزر التالي، كما ستجدها دائمًا في حسابك على المنصة ضمن قسم «شهاداتي».',
      'تحمل الشهادة رقمًا ورمز QR يتيحان لأي جهة التحقق من صحتها.',
      'رقم الشهادة: <b dir="ltr">' || esc_html(c.code) || '</b>'],
      'عرض الشهادة وتحميلها', 'certificate.html?c=' || c.code));
end $$;

revoke all on function public.issue_event_certificate(uuid, text, text, text, text) from public, anon, authenticated;
revoke all on function public.trg_event_certificate() from public, anon, authenticated;
revoke all on function public.mail_event_certificate(public.event_certificates, text, text) from public, anon, authenticated;
revoke all on function public.event_certificate_claim(text, text, text) from public, anon;
revoke all on function public.my_event_certificates() from public, anon;
grant execute on function public.event_certificate_claim(text, text, text) to authenticated;
grant execute on function public.my_event_certificates() to authenticated;
update security_state set value = value - 'event_certificate_claim' where key = 'anon_fn_allow';
