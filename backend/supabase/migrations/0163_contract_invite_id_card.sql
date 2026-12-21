-- The live-course contract signing link now also asks for photos of the ID card / passport (front and back), as the
-- owner asked (2026-12-21). The signer has no account, so uploads go to id-cards/invites/<token>/ and are accepted only
-- while that invite is open; contract_invite_sign checks both files exist. Staff read them through the existing policy.
-- Rollback: drop policy id_cards_invite_insert on storage.objects; drop function contract_invite_open(text); drop function contract_invite_sign(uuid,text,text,text,text,text,text,text,text,text,text);
-- re-apply contract_invite_sign from 0162; alter table contract_invites drop column id_front_path, drop column id_back_path.

alter table public.contract_invites add column if not exists id_front_path text, add column if not exists id_back_path text;

-- the invites table is admin-only under RLS, so the policy asks a definer function whether the folder's invite is open
create or replace function public.contract_invite_open(p_token text)
returns boolean language sql stable security definer set search_path to 'public' as $function$
  select exists (select 1 from contract_invites where token::text = p_token and status = 'sent' and expires_at > now());
$function$;
revoke all on function public.contract_invite_open(text) from public;
grant execute on function public.contract_invite_open(text) to anon, authenticated;

drop policy if exists id_cards_invite_insert on storage.objects;
create policy id_cards_invite_insert on storage.objects for insert to anon, authenticated
  with check (bucket_id = 'id-cards' and (storage.foldername(name))[1] = 'invites'
    and public.contract_invite_open((storage.foldername(name))[2])
    and name ~ '^invites/[0-9a-f-]{36}/(front|back)-[0-9]+\.jpg$');

drop function if exists public.contract_invite_sign(uuid, text, text, text, text, text, text, text, text);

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
      'يمكنك فتح العقد الموقّع وتحميله بصيغة PDF في أي وقت من الرابط نفسه.'], 'عرض العقد الموقّع', 'sign.html?t=' || i.token));
  for a in select id from profiles where role = 'admin' loop
    perform notify_user(a.id, 'n:csigned:' || i.id || ':' || a.id, 'success', '✍️ تم توقيع عقد دورة تفاعلية',
      v_name || ' وقّع عقد دورة «' || coalesce(i.fields->>'course', '') || '».', 'admin.html#contracts');
  end loop;
  return json_build_object('id', i.id);
end $function$;
revoke all on function public.contract_invite_sign(uuid, text, text, text, text, text, text, text, text, text, text) from public;
grant execute on function public.contract_invite_sign(uuid, text, text, text, text, text, text, text, text, text, text) to anon, authenticated;
