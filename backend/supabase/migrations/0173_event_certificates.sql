-- Certificates for finished programmes whose participants have no platform account (first: Research School, owner's request
-- 2026-12-24). A private link (claim.html?k=KEY) opens a form (name, email, WhatsApp) and issues the certificate at once.
-- Kept apart from courses/certificates, so nothing appears in the catalogue and no account is needed.
-- Rollback: restore verify_certificate from 0036, drop the three functions and the two tables, remove the two names from anon_fn_allow.

create table if not exists public.event_programs (
  id uuid primary key default gen_random_uuid(),
  key text not null unique default substr(replace(gen_random_uuid()::text, '-', ''), 1, 14),
  title text not null,
  code_prefix text not null default 'BE' check (code_prefix ~ '^[A-Z]{2}$'),
  kind text not null default 'interactive',
  starts_at timestamptz, ends_at timestamptz, issue_date timestamptz not null,
  hours numeric, open boolean not null default true, max_claims int not null default 500,
  known_note text, -- legacy_users.note of the people we already know from this programme (only marks them in the admin list)
  created_at timestamptz not null default now()
);
create table if not exists public.event_certificates (
  id uuid primary key default gen_random_uuid(),
  program_id uuid not null references public.event_programs(id),
  code text not null unique,
  holder_name text not null, email text not null, phone text not null,
  on_list boolean not null default false, revoked boolean not null default false,
  ip text, created_at timestamptz not null default now(),
  unique (program_id, email)
);
alter table public.event_programs enable row level security;
alter table public.event_certificates enable row level security;
revoke all on public.event_programs, public.event_certificates from anon;
grant select, insert, update on public.event_programs, public.event_certificates to authenticated;
drop policy if exists event_programs_admin on public.event_programs;
create policy event_programs_admin on public.event_programs for all using (is_admin()) with check (is_admin());
drop policy if exists event_certificates_admin on public.event_certificates;
create policy event_certificates_admin on public.event_certificates for all using (is_admin()) with check (is_admin());

create or replace function public.event_program_info(p_key text) returns json
language sql stable security definer set search_path to 'public' as $$
  select json_build_object('title', title, 'kind', kind, 'starts_at', starts_at, 'ends_at', ends_at, 'hours', hours, 'issued_at', issue_date, 'open', open)
    from event_programs where key = btrim(p_key);
$$;

create or replace function public.mail_event_certificate(c public.event_certificates, p_title text, p_key text) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  perform enqueue_email(p_key, c.email, 'تهانينا! شهادتك من Biosyn جاهزة 🎓',
    email_html('شهادتك جاهزة 🎓', array[
      'مرحبًا <b>' || esc_html(c.holder_name) || '</b>،',
      'تهانينا على إتمام <b dir="ltr">' || esc_html(p_title) || '</b>. صدرت شهادة الإتمام الخاصة بك.',
      'اضغط على الزر لفتح الشهادة وتحميلها بصيغة PDF. لكل شهادة رقم ورمز QR ليتمكن أي شخص من التحقق من صحتها.',
      'رقم الشهادة: <b dir="ltr">' || esc_html(c.code) || '</b>'],
      'افتح شهادتي وحمّلها PDF', 'certificate.html?c=' || c.code));
end $$;

create or replace function public.event_certificate_claim(p_key text, p_name text, p_email text, p_phone text) returns json
language plpgsql security definer set search_path to 'public' as $$
declare
  p event_programs; c event_certificates; a record;
  v_name text := btrim(regexp_replace(coalesce(p_name, ''), '\s+', ' ', 'g'));
  v_email text := lower(btrim(coalesce(p_email, '')));
  v_phone text := regexp_replace(translate(coalesce(p_phone, ''), '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹', '01234567890123456789'), '[^0-9+]', '', 'g');
  v_dig text := regexp_replace(v_phone, '\D', '', 'g');
begin
  if ip_blocked() or not chat_hit('ecc:' || client_ip(), 60) then raise exception 'too many requests'; end if;
  select * into p from event_programs where key = btrim(p_key) for update;
  if p.id is null then raise exception 'invalid link'; end if;
  if length(v_name) < 5 or length(v_name) > 60 or v_name !~ '\S \S' or v_name ~ '[<>{}0-9@/]' then raise exception 'bad name'; end if;
  if not valid_email(v_email) then raise exception 'bad email'; end if;
  if length(v_dig) not between 8 and 15 then raise exception 'bad phone'; end if;

  select * into c from event_certificates where program_id = p.id and email = v_email;
  if c.id is not null then
    if c.revoked then raise exception 'certificate revoked'; end if;
    -- same person coming back: show the certificate; anyone else only triggers a copy to the registered address (one a day)
    if right(regexp_replace(c.phone, '\D', '', 'g'), 8) = right(v_dig, 8) then
      return json_build_object('state', 'exists', 'code', c.code, 'name', c.holder_name);
    end if;
    perform mail_event_certificate(c, p.title, 'cert:ev:' || c.id || ':' || current_date);
    return json_build_object('state', 'resent');
  end if;

  if not p.open or (select count(*) from event_certificates where program_id = p.id) >= p.max_claims then raise exception 'registration closed'; end if;
  insert into event_certificates (program_id, code, holder_name, email, phone, ip, on_list)
  values (p.id, p.code_prefix || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8)), v_name, v_email, v_phone, client_ip(),
          p.known_note is not null and exists (select 1 from legacy_users l where l.note = p.known_note
            and (lower(btrim(l.email)) = v_email or right(regexp_replace(coalesce(l.phone, ''), '\D', '', 'g'), 8) = right(v_dig, 8))))
  returning * into c;
  perform mail_event_certificate(c, p.title, 'cert:ev:' || c.id);
  for a in select id from profiles where role = 'admin' loop
    perform notify_user(a.id, 'n:evc:' || c.id, 'info', 'شهادة جديدة: ' || p.title, c.holder_name || ' استخرج شهادته.', 'admin.html#eventcerts');
  end loop;
  return json_build_object('state', 'new', 'code', c.code, 'name', c.holder_name);
end $$;

-- the public check (verify page, QR and certificate page) now knows both kinds; the first branch is unchanged
create or replace function public.verify_certificate(p_code text) returns json
language sql stable security definer set search_path to 'public' as $$
  select coalesce((
  select json_build_object(
      'name', coalesce(nullif(btrim(ce.holder_name), ''), nullif(btrim(p.cert_name), ''), p.full_name),
      'course', c.title, 'kind', c.kind, 'issued_at', ce.issued_at, 'code', ce.code,
      'starts_at', c.starts_at, 'ends_at', c.ends_at,
      'hours', coalesce(c.hours, case when c.kind = 'recorded' then
                 round((select sum(l.duration_seconds) from lectures l where l.course_id = c.id) / 3600.0, 1) end),
      'founding', exists (select 1 from legacy_users lu where lu.user_id = ce.user_id and lu.founding))
    from certificates ce join profiles p on p.id = ce.user_id join courses c on c.id = ce.course_id
   where ce.code = upper(btrim(p_code))), (
  select json_build_object('name', e.holder_name, 'course', g.title, 'kind', g.kind, 'issued_at', g.issue_date, 'code', e.code,
      'starts_at', g.starts_at, 'ends_at', g.ends_at, 'hours', g.hours, 'founding', false)
    from event_certificates e join event_programs g on g.id = e.program_id
   where e.code = upper(btrim(p_code)) and not e.revoked));
$$;

revoke all on function public.mail_event_certificate(public.event_certificates, text, text) from public, anon, authenticated;
revoke all on function public.event_program_info(text) from public;
revoke all on function public.event_certificate_claim(text, text, text, text) from public;
grant execute on function public.event_program_info(text) to anon, authenticated;
grant execute on function public.event_certificate_claim(text, text, text, text) to anon, authenticated;
update security_state
   set value = (select jsonb_agg(distinct x) from jsonb_array_elements_text(coalesce(value, '[]') || '["event_program_info","event_certificate_claim"]'::jsonb) x)
 where key = 'anon_fn_allow';

-- noon UTC so the printed day is the same in every time zone
insert into event_programs (title, code_prefix, starts_at, ends_at, issue_date, hours, known_note)
select 'Research School', 'RS', '2026-09-15 12:00+00', '2026-10-24 12:00+00', '2026-10-24 12:00+00', 15, 'Biosyn Research School'
 where not exists (select 1 from event_programs where title = 'Research School');
