-- The signing link is valid for 24 hours instead of 30 days (owner's request 2026-12-21), and the admin can renew an
-- expired link (a new 24 hours, the same link emailed again).
-- Rollback: alter column expires_at set default now() + interval '30 days'; restore the email wording from 0166;
-- drop function admin_renew_contract_invite(uuid).

alter table public.contract_invites alter column expires_at set default now() + interval '24 hours';
update public.contract_invites set expires_at = least(expires_at, created_at + interval '24 hours') where status = 'sent';

do $$
declare d text;
begin
  d := pg_get_functiondef('public.admin_create_contract_invite(text,jsonb,boolean)'::regprocedure);
  d := replace(d, 'الرابط خاص بك وصالح لمدة 30 يومًا.', 'الرابط خاص بك وصالح لمدة <b>24 ساعة</b> فقط من وقت إرسال هذه الرسالة.');
  execute d;
end $$;

create or replace function public.admin_renew_contract_invite(p_id uuid)
returns json language plpgsql security definer set search_path to 'public' as $function$
declare i contract_invites;
begin
  if not is_admin() then raise exception 'admin only'; end if;
  update contract_invites set expires_at = now() + interval '24 hours' where id = p_id and status = 'sent' returning * into i;
  if i.id is null then raise exception 'not open'; end if;
  perform enqueue_email('cinvite:' || i.id || ':' || extract(epoch from now())::bigint, i.email, 'تذكير: عقد دورة «' || coalesce(i.fields->>'course', '') || '» بانتظار توقيعك · Biosyn Eg',
    email_html('عقد الدورة بانتظار توقيعك', array[
      'مرحبًا' || coalesce(' ' || esc_html(split_part(i.fields->>'name', ' ', 1)), '') || '،',
      'جدّدنا لك رابط توقيع عقد دورة <b>«' || esc_html(coalesce(i.fields->>'course', '')) || '»</b> على منصة Biosyn Eg.',
      'افتح الرابط، واقرأ بنود العقد، ثم أكمل بياناتك ووقّع إلكترونيًا. ونتفق معك على تاريخ بدء العقد وتاريخ انتهائه عبر واتساب بعد توقيعك.',
      'الرابط صالح لمدة <b>24 ساعة</b> فقط من وقت إرسال هذه الرسالة.'],
      'مراجعة العقد وتوقيعه', 'sign.html?t=' || i.token));
  return json_build_object('id', i.id, 'expires_at', i.expires_at);
end $function$;
revoke all on function public.admin_renew_contract_invite(uuid) from public, anon;
grant execute on function public.admin_renew_contract_invite(uuid) to authenticated;
