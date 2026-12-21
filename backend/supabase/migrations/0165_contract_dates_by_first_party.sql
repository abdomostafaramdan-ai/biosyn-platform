-- Live-course contract, owner's request (2026-12-21): no marketing date; the start and end dates of the contract are left
-- for the first party, who fills them in after the instructor signs and then emails the instructor the final copy.
-- The signed text (and its hash) stays exactly as signed; the completed text is kept beside it as final_body.
-- Rollback: re-activate template instructor_live v1 and deactivate v2; re-apply the functions from 0162/0163;
-- drop function admin_complete_contract_invite(uuid, text, text); drop columns final_body, final_sha256, completed_at.

alter table public.contract_invites add column if not exists final_body text, add column if not exists final_sha256 text,
  add column if not exists completed_at timestamptz;

insert into public.contract_templates (kind, version, title, body, active)
select 'instructor_live', 2, t.title,
       replace(t.body, '1. يبدأ هذا العقد من {{start}} وينتهي في {{end}}، ويبدأ تسويق الدورة من تاريخ {{marketing}}.',
               '1. يبدأ هذا العقد من {{start}} وينتهي في {{end}}. ويفوّض الطرف الثاني الطرف الأول في تحديد هذين التاريخين بعد التوقيع، على أن يرسل إليه النسخة النهائية من العقد متضمنةً لهما على بريده الإلكتروني.'),
       true
  from public.contract_templates t
 where t.kind = 'instructor_live' and t.version = 1
   and not exists (select 1 from public.contract_templates where kind = 'instructor_live' and version = 2);
update public.contract_templates set active = false where kind = 'instructor_live' and version < 2;

create or replace function public.render_contract_invite(i public.contract_invites, p_name text, p_nationality text, p_id_type text,
                                                         p_id_number text, p_address text, p_phone text)
returns json language plpgsql stable security definer set search_path to 'public', 'extensions' as $function$
declare t contract_templates; b text; f jsonb := i.fields; v text; k text;
        blank text := '.......................';
        fee numeric := coalesce(nullif(i.fields->>'fee', '')::numeric, 12000);
begin
  select * into t from contract_templates where id = i.template_id;
  b := btrim(t.body, E'\n');
  for k, v in select * from (values
      ('date', to_char(coalesce(i.signed_at, now()) at time zone 'Africa/Cairo', 'DD/MM/YYYY')),
      ('name', nullif(btrim(coalesce(p_name, f->>'name', '')), '')),
      ('nationality', nullif(btrim(coalesce(p_nationality, '')), '')),
      ('id_label', case when p_id_type = 'passport' then 'رقم جواز السفر' else 'الرقم القومي' end),
      ('id_number', nullif(btrim(coalesce(p_id_number, '')), '')),
      ('address', nullif(btrim(coalesce(p_address, '')), '')),
      ('phone', nullif(btrim(coalesce(p_phone, f->>'phone', '')), '')),
      ('email', i.email),
      ('course', nullif(f->>'course', '')),
      ('sessions', nullif(f->>'sessions', '')),
      ('hours', nullif(f->>'hours', '')),
      ('start', coalesce(nullif(f->>'start', ''), '[يحدده الطرف الأول]')),
      ('end', coalesce(nullif(f->>'end', ''), '[يحدده الطرف الأول]')),
      ('fee', to_char(fee, 'FM999,999,999')),
      ('half', to_char(fee / 2, 'FM999,999,999')),
      ('fee_words', coalesce(nullif(f->>'fee_words', ''), case when fee = 12000 then 'اثنا عشر ألف جنيه مصري' else to_char(fee, 'FM999,999,999') || ' جنيه مصري' end))
    ) x(a, c) loop
    b := replace(b, '{{' || k || '}}', coalesce(v, blank));
  end loop;
  return json_build_object('title', t.title, 'version', t.version, 'body', b, 'sha256', encode(digest(b, 'sha256'), 'hex'));
end $function$;
revoke all on function public.render_contract_invite(public.contract_invites, text, text, text, text, text, text) from public, anon, authenticated;

-- admin: prepare a contract for one instructor and (optionally) email the signing link
create or replace function public.admin_create_contract_invite(p_email text, p_fields jsonb, p_send boolean default true)
returns json language plpgsql security definer set search_path to 'public' as $function$
declare v contract_invites; t uuid; v_email text := lower(btrim(coalesce(p_email, ''))); f jsonb;
begin
  if not is_admin() then raise exception 'admin only'; end if;
  if not valid_email(v_email) then raise exception 'bad email'; end if;
  select id into t from contract_templates where kind = 'instructor_live' and active order by version desc limit 1;
  if t is null then raise exception 'no template'; end if;
  f := jsonb_strip_nulls(jsonb_build_object(
    'name', left(btrim(p_fields->>'name'), 120), 'phone', left(btrim(p_fields->>'phone'), 30), 'course', left(btrim(p_fields->>'course'), 160),
    'sessions', left(btrim(p_fields->>'sessions'), 10), 'hours', left(btrim(p_fields->>'hours'), 10),
    'start', left(btrim(p_fields->>'start'), 20), 'end', left(btrim(p_fields->>'end'), 20),
    'fee', nullif(regexp_replace(coalesce(p_fields->>'fee', ''), '[^0-9.]', '', 'g'), ''), 'fee_words', left(btrim(p_fields->>'fee_words'), 120)));
  if coalesce(f->>'course', '') = '' then raise exception 'course required'; end if;
  insert into contract_invites (template_id, email, fields, created_by) values (t, v_email, f, auth.uid()) returning * into v;
  if p_send then
    perform enqueue_email('cinvite:' || v.id, v_email, 'عقد دورة «' || (f->>'course') || '» للتوقيع الإلكتروني · Biosyn Eg',
      email_html('عقد الدورة جاهز للتوقيع', array[
        'مرحبًا' || coalesce(' ' || esc_html(split_part(f->>'name', ' ', 1)), '') || '،',
        'أعددنا لك عقد تقديم دورة <b>«' || esc_html(f->>'course') || '»</b> التفاعلية على منصة Biosyn Eg.',
        'افتح الرابط، واقرأ بنود العقد، ثم أكمل بياناتك ووقّع إلكترونيًا. لا يحتاج ذلك إلى إنشاء حساب، ويستغرق دقيقتين تقريبًا.',
        'تواريخ بدء العقد وانتهائه يحددها فريق Biosyn بعد توقيعك، ثم نرسل إليك <b>النسخة النهائية من العقد</b> متضمنةً هذه التواريخ على بريدك الإلكتروني.',
        'الرابط خاص بك وصالح لمدة 30 يومًا.'],
        'مراجعة العقد وتوقيعه', 'sign.html?t=' || v.token));
  end if;
  return json_build_object('id', v.id, 'token', v.token, 'path', 'sign.html?t=' || v.token);
end $function$;
revoke all on function public.admin_create_contract_invite(text, jsonb, boolean) from public, anon;
grant execute on function public.admin_create_contract_invite(text, jsonb, boolean) to authenticated;

create or replace function public.contract_invite_view(p_token uuid, p_name text default null, p_nationality text default null,
  p_id_type text default 'national_id', p_id_number text default null, p_address text default null, p_phone text default null)
returns json language plpgsql security definer set search_path to 'public' as $function$
declare i contract_invites; r json; sig text;
begin
  select * into i from contract_invites where token = p_token;
  if i.id is null or i.status = 'void' then return json_build_object('state', 'invalid'); end if;
  sig := (select value from app_settings where key = 'founder_signature');
  if i.status = 'signed' then
    return json_build_object('state', 'signed', 'id', i.id, 'title', (select title from contract_templates where id = i.template_id),
      'version', (select version from contract_templates where id = i.template_id), 'body', coalesce(i.final_body, i.body), 'body_sha256', coalesce(i.final_sha256, i.body_sha256),
      'final', i.completed_at is not null, 'completed_at', i.completed_at,
      'signer_name', i.signer_name, 'signer_email', i.email, 'signature_png', i.signature_png, 'signed_at', i.signed_at, 'ip', i.ip, 'founder_sig', sig);
  end if;
  if i.expires_at < now() then return json_build_object('state', 'expired'); end if;
  if i.viewed_at is null then update contract_invites set viewed_at = now() where id = i.id; end if;
  r := render_contract_invite(i, p_name, p_nationality, p_id_type, p_id_number, p_address, p_phone);
  return (r::jsonb || jsonb_build_object('state', 'open', 'id', i.id, 'email', i.email, 'name', i.fields->>'name', 'phone', i.fields->>'phone',
                                         'course', i.fields->>'course', 'founder_sig', sig))::json;
end $function$;
revoke all on function public.contract_invite_view(uuid, text, text, text, text, text, text) from public;
grant execute on function public.contract_invite_view(uuid, text, text, text, text, text, text) to anon, authenticated;

create or replace function public.contract_invite_sign(p_token uuid, p_sha256 text, p_name text, p_nationality text, p_id_type text,
  p_id_number text, p_address text, p_phone text, p_signature text, p_id_front text, p_id_back text)
returns json language plpgsql security definer set search_path to 'public' as $function$
declare i contract_invites; r json; h json; v_ip text; v_ua text; a record;
        v_name text := regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g');
        v_num text := upper(regexp_replace(coalesce(p_id_number, ''), '[^0-9A-Za-z]', '', 'g'));
begin
  select * into i from contract_invites where token = p_token for update;
  if i.id is null or i.status = 'void' then raise exception 'invalid link'; end if;
  if i.status = 'signed' then return json_build_object('id', i.id, 'already', true); end if;
  if i.expires_at < now() then raise exception 'link expired'; end if;
  if length(v_name) < 5 or array_length(string_to_array(v_name, ' '), 1) < 3 then raise exception 'type your full name'; end if;
  if coalesce(p_id_type, '') not in ('national_id', 'passport') then raise exception 'id type'; end if;
  if p_id_type = 'national_id' and not valid_egyptian_nid(v_num) then raise exception 'invalid national id'; end if;
  if p_id_type = 'passport' and v_num !~ '^[A-Z0-9]{6,15}$' then raise exception 'invalid passport number'; end if;
  if length(btrim(coalesce(p_address, ''))) < 5 then raise exception 'address required'; end if;
  if length(btrim(coalesce(p_nationality, ''))) < 2 then raise exception 'nationality required'; end if;
  if length(regexp_replace(coalesce(p_phone, ''), '\D', '', 'g')) < 8 then raise exception 'phone required'; end if;
  if p_id_front is null or p_id_back is null
     or p_id_front !~ ('^invites/' || p_token::text || '/front-[0-9]+\.jpg$') or p_id_back !~ ('^invites/' || p_token::text || '/back-[0-9]+\.jpg$')
     or not exists (select 1 from storage.objects where bucket_id = 'id-cards' and name = p_id_front)
     or not exists (select 1 from storage.objects where bucket_id = 'id-cards' and name = p_id_back) then
    raise exception 'upload your id card';
  end if;
  if p_signature !~ '^data:image/png;base64,' or length(p_signature) < 1500 or length(p_signature) > 400000 then raise exception 'draw your signature'; end if;
  r := render_contract_invite(i, v_name, btrim(p_nationality), p_id_type, v_num, btrim(p_address), btrim(p_phone));
  if r->>'sha256' <> p_sha256 then raise exception 'contract changed, reload the page'; end if;
  begin h := current_setting('request.headers', true)::json; exception when others then h := null; end;
  v_ip := split_part(coalesce(h->>'cf-connecting-ip', h->>'x-forwarded-for', h->>'x-real-ip', ''), ',', 1);
  v_ua := left(coalesce(h->>'user-agent', ''), 300);
  update contract_invites set status = 'signed', signer_name = v_name, nationality = left(btrim(p_nationality), 40), id_type = p_id_type,
         id_number = v_num, address = left(btrim(p_address), 200), phone = left(btrim(p_phone), 30), body = r->>'body', body_sha256 = r->>'sha256',
         signature_png = p_signature, id_front_path = p_id_front, id_back_path = p_id_back, signed_at = now(), ip = nullif(v_ip, ''), user_agent = nullif(v_ua, '')
   where id = i.id;
  perform enqueue_email('csigned:' || i.id, i.email, 'نسخة من عقد الدورة الموقّع · Biosyn Eg',
    email_html('تم توقيع العقد ✓', array[
      'أهلاً ' || esc_html(split_part(v_name, ' ', 1)) || '، وقّعت إلكترونيًا على <b>' || esc_html(r->>'title') || '</b> الخاص بدورة <b>«' || esc_html(coalesce(i.fields->>'course', '')) || '»</b>.',
      'تاريخ التوقيع: <span dir="ltr">' || to_char(now() at time zone 'Africa/Cairo', 'YYYY-MM-DD HH24:MI') || '</span> (بتوقيت القاهرة) · رقم العقد: <span dir="ltr">' || upper(left(i.id::text, 8)) || '</span>',
      'سيستكمل فريق Biosyn تواريخ بدء العقد وانتهائه، ثم نرسل إليك النسخة النهائية من العقد على بريدك الإلكتروني.'], 'عرض العقد الموقّع', 'sign.html?t=' || i.token));
  for a in select id from profiles where role = 'admin' loop
    perform notify_user(a.id, 'n:csigned:' || i.id || ':' || a.id, 'success', '✍️ تم توقيع عقد دورة تفاعلية',
      v_name || ' وقّع عقد دورة «' || coalesce(i.fields->>'course', '') || '». حدّد تواريخ العقد وابعتله النسخة النهائية.', 'admin.html#contracts');
  end loop;
  return json_build_object('id', i.id);
end $function$;
revoke all on function public.contract_invite_sign(uuid, text, text, text, text, text, text, text, text, text, text) from public;
grant execute on function public.contract_invite_sign(uuid, text, text, text, text, text, text, text, text, text, text) to anon, authenticated;


-- admin: fill in the contract dates after the instructor has signed, and email him the final copy
create or replace function public.admin_complete_contract_invite(p_id uuid, p_start text, p_end text)
returns json language plpgsql security definer set search_path to 'public', 'extensions' as $function$
declare i contract_invites; r json;
begin
  if not is_admin() then raise exception 'admin only'; end if;
  select * into i from contract_invites where id = p_id for update;
  if i.id is null or i.status <> 'signed' then raise exception 'not signed yet'; end if;
  if nullif(btrim(coalesce(p_start, '')), '') is null or nullif(btrim(coalesce(p_end, '')), '') is null then raise exception 'dates required'; end if;
  i.fields := i.fields || jsonb_build_object('start', left(btrim(p_start), 20), 'end', left(btrim(p_end), 20));
  r := render_contract_invite(i, i.signer_name, i.nationality, i.id_type, i.id_number, i.address, i.phone);
  update contract_invites set fields = i.fields, final_body = r->>'body', final_sha256 = r->>'sha256', completed_at = now() where id = i.id;
  perform enqueue_email('cfinal:' || i.id || ':' || extract(epoch from now())::bigint, i.email, 'النسخة النهائية من عقد دورة «' || coalesce(i.fields->>'course', '') || '» · Biosyn Eg',
    email_html('النسخة النهائية من العقد', array[
      'مرحبًا ' || esc_html(split_part(coalesce(i.signer_name, ''), ' ', 1)) || '،',
      'استكملنا تواريخ عقد دورة <b>«' || esc_html(coalesce(i.fields->>'course', '')) || '»</b>: يبدأ العقد في <b>' || esc_html(btrim(p_start)) || '</b> وينتهي في <b>' || esc_html(btrim(p_end)) || '</b>.',
      'هذه هي النسخة النهائية المعتمدة من العقد، ويمكنك فتحها وتحميلها بصيغة PDF من الرابط التالي في أي وقت.'],
      'عرض النسخة النهائية', 'sign.html?t=' || i.token));
  return json_build_object('id', i.id, 'completed_at', now());
end $function$;
revoke all on function public.admin_complete_contract_invite(uuid, text, text) from public, anon;
grant execute on function public.admin_complete_contract_invite(uuid, text, text) to authenticated;
