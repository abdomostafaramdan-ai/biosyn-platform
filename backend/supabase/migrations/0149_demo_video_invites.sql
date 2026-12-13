-- Teaching demo video for people who applied as instructors before the field existed (approved or still pending).
-- Each gets an email with a private link (demo-video.html?t=<token>); the page uploads to Bunny through bunny-upload
-- without a login, and the video is attached to their original request as 'bunny:<library>/<video>', so it appears
-- in the admin request view next to the CV.

create table if not exists public.demo_video_invites (
  token        uuid primary key default gen_random_uuid(),
  request_id   uuid not null unique references public.requests(id) on delete cascade,
  email        text not null,
  name         text,
  created_at   timestamptz not null default now(),
  pending_ref  text,          -- slot issued, upload not confirmed yet
  uploaded_at  timestamptz
);
alter table public.demo_video_invites enable row level security;   -- service role only
create policy dvi_staff_read on public.demo_video_invites for select to authenticated using (is_staff());

-- the page calls bunny-upload; these run there with the service role
create or replace function public.demo_invite_attach(p_token uuid, p_ref text) returns boolean
language plpgsql security definer set search_path = public as $$
declare i demo_video_invites%rowtype;
begin
  select * into i from demo_video_invites where token = p_token for update;
  if not found or i.pending_ref is distinct from p_ref or not instructor_demo_ok(p_ref) then return false; end if;
  update requests set payload = coalesce(payload, '{}'::jsonb)
      || jsonb_build_object('فيديو الشرح (3 دقائق)', 'bunny:' || p_ref, 'تاريخ رفع الفيديو', to_char(now() at time zone 'Africa/Cairo', 'YYYY-MM-DD HH24:MI'))
    where id = i.request_id;
  update demo_video_invites set uploaded_at = now(), pending_ref = null where token = p_token;
  return true;
end $$;
revoke all on function public.demo_invite_attach(uuid, text) from public, anon, authenticated;

-- One invite per person: their latest instructor request that is not rejected and has no video yet.
-- Queues the email through enqueue_email (dedupe key per request, so re-running never sends twice).
-- Returns the number of emails queued. Admin only (or the service role / SQL editor).
create or replace function public.send_demo_video_invites() returns int
language plpgsql security definer set search_path = public as $$
declare r record; v_tok uuid; n int := 0; v_first text; v_accepted boolean;
begin
  if auth.uid() is not null and not is_admin() then raise exception 'admin only'; end if;
  for r in
    select distinct on (lower(q.email)) q.id, q.email, q.name, q.status::text as status
    from requests q
    where q.type::text like 'instructor%'
      and q.status::text <> 'rejected'
      and valid_email(btrim(coalesce(q.email, '')))
      and not is_excluded_email(btrim(q.email))
      and not (coalesce(q.payload, '{}'::jsonb) ? 'فيديو الشرح (3 دقائق)')
    order by lower(q.email), q.created_at desc
  loop
    insert into demo_video_invites (request_id, email, name) values (r.id, btrim(r.email), r.name)
      on conflict (request_id) do nothing;
    select token into v_tok from demo_video_invites where request_id = r.id;
    if exists (select 1 from email_outbox where dedupe_key = 'demo_invite:' || r.id) then continue; end if;
    v_first := nullif(split_part(btrim(coalesce(r.name, '')), ' ', 1), '');
    v_accepted := r.status = 'accepted';
    perform enqueue_email('demo_invite:' || r.id, btrim(r.email),
      'خطوة أخيرة في ملفك كمحاضر: فيديو شرح 3 دقائق',
      email_html(
        'فيديو شرح قصير لملفك كمحاضر',
        array[
          'أهلًا ' || esc_html(coalesce(v_first, 'دكتور')) || '،',
          case when v_accepted
            then 'شكرًا إنك جزء من فريق محاضري Biosyn. بنكمّل ملفات المحاضرين بفيديو قصير يوضّح أسلوبك في الشرح، عشان نرشّحك للدورات والطلاب المناسبين.'
            else 'وصلنا طلبك للانضمام كمحاضر في Biosyn، وعشان نكمّل مراجعته محتاجين منك فيديو قصير يوضّح أسلوبك في الشرح.' end,
          '<b>المطلوب:</b> فيديو لا يزيد عن <b>3 دقائق</b> تشرح فيه أي موضوع في تخصصك، كأنك بتشرح لطلابك.',
          '<b>الملف:</b> MP4 أو MOV، حجمه لا يزيد عن <b>1 جيجابايت</b>. تصوير الموبايل بجودة 1080p كافي (3 دقائق تقريبًا 100 إلى 300 ميجا).',
          'الفيديو للمراجعة الداخلية فقط ومش هيتنشر. اضغط الزر وارفعه من الموبايل أو الكمبيوتر، من غير تسجيل دخول.'
        ],
        'ارفع فيديو الشرح',
        'demo-video.html?t=' || v_tok));
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function public.send_demo_video_invites() from public, anon;
grant execute on function public.send_demo_video_invites() to authenticated;
