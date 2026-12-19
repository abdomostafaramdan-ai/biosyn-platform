-- Owner's request (2026-12-19):
--  1. A capture/record attempt on a lecture: the first one warns the student (on screen, in the bell and by email);
--     repeating it bans the account (bell + email). The ban keeps the subscription days running (see 0160).
--  2. Every new message (course question, ticket/complaint, staff reply) also lands in the recipient's bell,
--     not only in their inbox and email.
--  3. Admins can send a notification (one user, students, instructors or everyone; optional email) and start a
--     direct message with any user from the dashboard.
-- Rollback: drop trigger notify_thread_message on thread_messages; drop functions trg_notify_thread_message(),
-- admin_send_notification(text,text,text,text,text,boolean), admin_message_user(uuid,text,text); re-apply 0160 and
-- the report_security_incident body from 0113.

-- ---------- 1. ban: tell the user (bell + email); unban: tell them and clear their capture strikes ----------
create or replace function public.apply_user_ban(p_user uuid, p_reason text, p_by uuid)
returns void language plpgsql security definer set search_path to 'public' as $function$
declare v_email text; v_was timestamptz;
begin
  select banned_at into v_was from profiles where id = p_user;
  perform set_config('biosyn.ban', '1', true);
  update profiles set banned_at = coalesce(banned_at, now()), banned_reason = left(p_reason, 300) where id = p_user;
  perform set_config('biosyn.ban', '', true);
  update auth.users set banned_until = 'infinity' where id = p_user;
  if v_was is null then
    perform notify_user(p_user, 'n:ban:' || gen_random_uuid(), 'warning', '⛔ تم حظر حسابك',
      'سبب الحظر: ' || coalesce(p_reason, '') || '. مدة اشتراكك مستمرة في الاحتساب خلال الحظر. للاستفسار: واتساب 01069151456.', 'account.html');
    select email into v_email from auth.users where id = p_user;
    perform enqueue_email('secban:' || p_user || ':' || extract(epoch from now())::bigint, v_email, 'تم حظر حسابك على Biosyn Eg',
      email_html('تم حظر حسابك', array[
        'نُعلمك بأنه تم حظر حسابك على منصة Biosyn Eg.',
        'سبب الحظر: <b>' || esc_html(coalesce(p_reason, '')) || '</b>',
        'خلال فترة الحظر لا يمكنك تسجيل الدخول أو مشاهدة المحاضرات، ومدة اشتراكك مستمرة في الاحتساب ولا تتوقف.',
        'إذا كنت ترى أن ذلك حدث عن طريق الخطأ، فتواصل معنا عبر البريد الإلكتروني contact@biosyneg.com أو عبر واتساب على الرقم <span dir="ltr">01069151456</span>.']));
  end if;
end $function$;
revoke all on function public.apply_user_ban(uuid, text, uuid) from public, anon, authenticated;

create or replace function public.admin_ban_user(p_user uuid, p_ban boolean, p_reason text default null)
returns void language plpgsql security definer set search_path to 'public' as $function$
declare v_email text; v_was timestamptz;
begin
  if not is_admin() then raise exception 'admin only'; end if;
  if p_user = auth.uid() then raise exception 'cannot ban yourself'; end if;
  if (select role::text from profiles where id = p_user) = 'admin' then raise exception 'cannot ban an admin'; end if;
  if p_ban then
    perform apply_user_ban(p_user, coalesce(nullif(btrim(p_reason), ''), 'حظر من الإدارة'), auth.uid());
  else
    select banned_at into v_was from profiles where id = p_user;
    perform set_config('biosyn.ban', '1', true);
    update profiles set banned_at = null, banned_reason = null where id = p_user;
    perform set_config('biosyn.ban', '', true);
    update auth.users set banned_until = null where id = p_user;
    -- a lifted ban starts the capture strikes again from zero (like resuming a paused subscription did)
    update security_incidents set pardoned_at = now() where user_id = p_user and pardoned_at is null;
    if v_was is not null then
      perform notify_user(p_user, 'n:unban:' || gen_random_uuid(), 'success', '✓ تم رفع الحظر عن حسابك',
        'يمكنك الآن تسجيل الدخول ومشاهدة المحاضرات بما تبقى من مدة اشتراكك.', 'account.html');
      select email into v_email from auth.users where id = p_user;
      perform enqueue_email('secunban:' || p_user || ':' || extract(epoch from now())::bigint, v_email, 'تم رفع الحظر عن حسابك · Biosyn Eg',
        email_html('تم رفع الحظر عن حسابك ✓', array[
          'يسعدنا إبلاغك بأنه تم رفع الحظر عن حسابك على منصة Biosyn Eg.',
          'يمكنك الآن تسجيل الدخول ومشاهدة المحاضرات بما تبقى من مدة اشتراكك.',
          'نذكّرك بأن تصوير المحاضرات أو تسجيلها مخالف لشروط الاستخدام، وتكرار ذلك يؤدي إلى حظر الحساب مجددًا.'], 'تسجيل الدخول', 'login.html'));
    end if;
  end if;
end $function$;

-- ---------- 1b. capture attempt: warn (screen + bell + email), then ban ----------
create or replace function public.report_security_incident(p_kind text, p_lecture uuid default null, p_detail jsonb default '{}'::jsonb)
returns json language plpgsql security definer set search_path to 'public' as $function$
declare
  v_uid uuid := auth.uid(); v_role text; v_cfg jsonb := security_settings(); v_strikes int; v_action text := 'logged';
  v_name text; v_email text; a record; v_detail jsonb; v_what text; v_left int; v_course text;
begin
  if v_uid is null then raise exception 'not signed in'; end if;
  if p_kind not in ('capture_shortcut', 'devtools', 'record_shortcut') then raise exception 'bad kind'; end if;
  select role::text, full_name into v_role, v_name from profiles where id = v_uid;
  if (select banned_at from profiles where id = v_uid) is not null then return json_build_object('action', 'banned'); end if;
  if (select count(*) from security_incidents where user_id = v_uid and created_at > now() - interval '1 hour') >= 30 then
    return json_build_object('action', 'logged');
  end if;
  v_detail := jsonb_build_object('ua', left(coalesce(p_detail->>'ua', ''), 300), 'key', left(coalesce(p_detail->>'key', ''), 40),
                                 'screen', left(coalesce(p_detail->>'screen', ''), 40), 'page', left(coalesce(p_detail->>'page', ''), 200));
  select count(*) + 1 into v_strikes from security_incidents
   where user_id = v_uid and kind in ('capture_shortcut', 'record_shortcut') and pardoned_at is null and created_at > now() - interval '30 days';
  if p_kind in ('capture_shortcut', 'record_shortcut') and v_role = 'student' then
    if coalesce((v_cfg->>'auto_ban')::boolean, true) and v_strikes >= greatest(coalesce((v_cfg->>'ban_after')::int, 2), 1) then
      v_action := 'banned';
    else
      v_action := 'warned';
    end if;
  end if;
  insert into security_incidents (user_id, kind, lecture_id, detail, action) values (v_uid, p_kind, p_lecture, v_detail, v_action);
  v_what := case p_kind when 'capture_shortcut' then 'محاولة تصوير الشاشة' when 'record_shortcut' then 'محاولة تسجيل الشاشة' else 'فتح أدوات المطوّر' end;
  select email into v_email from auth.users where id = v_uid;

  if v_action = 'banned' then
    perform apply_user_ban(v_uid, 'تكرار ' || v_what || ' أثناء مشاهدة المحاضرات', null);
  elsif v_action = 'warned' then
    v_left := greatest(coalesce((v_cfg->>'ban_after')::int, 2) - v_strikes, 0);
    select c.title into v_course from lectures l join courses c on c.id = l.course_id where l.id = p_lecture;
    perform notify_user(v_uid, 'n:secwarn:' || gen_random_uuid(), 'warning', '⚠️ تحذير: ممنوع تصوير المحاضرات',
      'رصدنا ' || v_what || ' أثناء مشاهدة المحاضرة. المحتوى محمي ومربوط بحسابك، وتكرار المحاولة سيؤدي إلى حظر حسابك.', 'courses.html');
    perform enqueue_email('secwarn:' || v_uid || ':' || extract(epoch from now())::bigint, v_email, '⚠️ تحذير بخصوص تصوير المحاضرات · Biosyn Eg',
      email_html('تحذير: ممنوع تصوير المحاضرات', array[
        'رصدت المنصة <b>' || v_what || '</b> أثناء مشاهدة محاضرة' || coalesce(' في دورة <b>' || esc_html(v_course) || '</b>', '') || ' من حسابك.',
        'محتوى المحاضرات محمي ومرتبط بحسابك، وتصويره أو تسجيله مخالف لشروط الاستخدام.',
        case when v_left <= 1 then '<b>تكرار المحاولة مرة أخرى سيؤدي إلى حظر حسابك تلقائيًا</b>، مع استمرار احتساب مدة الاشتراك خلال فترة الحظر.'
             else 'تكرار المحاولة سيؤدي إلى حظر حسابك تلقائيًا، مع استمرار احتساب مدة الاشتراك خلال فترة الحظر.' end,
        'إذا لم تكن أنت من قام بذلك، فننصحك بتغيير كلمة المرور فورًا والتواصل معنا.'], 'حسابي', 'account.html'));
  end if;

  if v_action = 'banned' or not exists (select 1 from security_incidents where user_id = v_uid and kind = p_kind
                                         and created_at > now() - interval '1 hour' and created_at < now()) then
    for a in select id from profiles where role = 'admin' loop
      perform notify_user(a.id, 'n:sec:' || gen_random_uuid(), case when v_action = 'banned' then 'warning' else 'info' end,
        case when v_action = 'banned' then '⛔ تم حظر حساب تلقائيًا' else '⚠️ تنبيه أمني على المحاضرات' end,
        coalesce(v_name, '') || ' (' || coalesce(v_email, '') || ') · ' || v_what
        || case when v_action = 'banned' then ' — اتحظر تلقائيًا وأيام اشتراكه بتتعد. تقدر ترفع الحظر من مركز الأمان.'
                when v_action = 'warned' then ' — خد تحذير على الشاشة وفي الإشعارات والإيميل.' else '' end,
        'admin.html#security');
    end loop;
  end if;
  return json_build_object('action', v_action, 'strikes', v_strikes);
end $function$;

-- ---------- 2. every new message also lands in the recipient's bell ----------
create or replace function public.trg_notify_thread_message()
returns trigger language plpgsql security definer set search_path to 'public' as $function$
declare t threads; a record; v_snip text := left(regexp_replace(coalesce(new.body, ''), '\s+', ' ', 'g'), 140);
begin
  select * into t from threads where id = new.thread_id;
  if t.id is null then return new; end if;
  if new.role = 'student' then
    if t.kind = 'course' and t.instructor_id is not null then
      perform notify_user(t.instructor_id, 'n:msg:' || new.id, 'info', '💬 سؤال جديد من طالب',
        coalesce(nullif(t.student_name, ''), 'طالب') || ' · ' || t.subject || ': ' || v_snip, 'instructor.html#messages');
    else
      for a in select id from profiles where role = 'admin' loop
        perform notify_user(a.id, 'n:msg:' || new.id || ':' || a.id, case when t.kind = 'ticket' then 'warning' else 'info' end,
          case when t.kind = 'ticket' then '🎫 رسالة جديدة في تذكرة/شكوى' else '💬 سؤال طالب في دورة بدون محاضر' end,
          coalesce(nullif(t.student_name, '') || ' · ', '') || t.subject || ': ' || v_snip,
          case when t.kind = 'ticket' then 'admin.html#tickets' else 'admin.html#questions' end);
      end loop;
    end if;
  elsif t.student_id is not null and t.student_id is distinct from new.sender_id then
    perform notify_user(t.student_id, 'n:msg:' || new.id, 'info',
      case when t.kind = 'ticket' then '💬 رسالة جديدة من فريق Biosyn' else '💬 ردّ المحاضر على سؤالك' end,
      t.subject || ': ' || v_snip, 'account.html#messages');
  end if;
  return new;
end $function$;
revoke all on function public.trg_notify_thread_message() from public, anon, authenticated;
drop trigger if exists notify_thread_message on public.thread_messages;
create trigger notify_thread_message after insert on public.thread_messages for each row execute function public.trg_notify_thread_message();

-- ---------- 3a. admin: send a notification (bell, optional email) ----------
create or replace function public.admin_send_notification(p_audience text, p_email text, p_title text, p_body text,
                                                          p_link text default null, p_send_email boolean default false)
returns json language plpgsql security definer set search_path to 'public' as $function$
declare v_batch text := gen_random_uuid()::text; v_link text := nullif(btrim(coalesce(p_link, '')), ''); u record; n int := 0; m int := 0;
        v_title text := left(btrim(coalesce(p_title, '')), 120); v_body text := left(btrim(coalesce(p_body, '')), 600);
begin
  if not is_admin() then raise exception 'admin only'; end if;
  if v_title = '' then raise exception 'title required'; end if;
  if p_audience not in ('user', 'students', 'instructors', 'all') then raise exception 'bad audience'; end if;
  -- only a page of this site or an https link
  if v_link is not null and not (v_link ~ '^https://[^\s"<>]+$' or v_link ~ '^[A-Za-z0-9_./#?=&%-]+$') or v_link ~* '^\s*javascript:' then
    raise exception 'bad link';
  end if;
  for u in
    select p.id, au.email from profiles p join auth.users au on au.id = p.id
     where p.banned_at is null and case p_audience
       when 'user' then lower(au.email) = lower(btrim(coalesce(p_email, '')))
       when 'students' then p.role::text = 'student'
       when 'instructors' then p.role::text = 'instructor'
       else true end
  loop
    perform notify_user(u.id, 'n:adm:' || v_batch || ':' || u.id, 'info', v_title, nullif(v_body, ''), coalesce(v_link, 'account.html'));
    n := n + 1;
    if p_send_email and not is_excluded_email(u.email)
       and (p_audience = 'user' or not exists (select 1 from email_optouts o where lower(o.email) = lower(u.email))) then
      perform enqueue_email('anote:' || v_batch || ':' || u.id, u.email, v_title || ' · Biosyn Eg',
        email_html(v_title, array[replace(esc_html(v_body), E'\n', '<br>')], 'افتح المنصة',
          case when v_link ~ '^https://' then null else coalesce(v_link, 'account.html') end));
      m := m + 1;
    end if;
  end loop;
  if p_audience = 'user' and n = 0 then raise exception 'user not found'; end if;
  return json_build_object('notified', n, 'emailed', m);
end $function$;
revoke all on function public.admin_send_notification(text, text, text, text, text, boolean) from public, anon;
grant execute on function public.admin_send_notification(text, text, text, text, text, boolean) to authenticated;

-- ---------- 3b. staff: open a direct message with any user ----------
create or replace function public.admin_message_user(p_user uuid, p_subject text, p_body text)
returns uuid language plpgsql security definer set search_path to 'public' as $function$
declare v_id uuid; v_name text; v_email text;
begin
  if not is_staff() then raise exception 'not allowed'; end if;
  if nullif(btrim(coalesce(p_body, '')), '') is null then raise exception 'empty message'; end if;
  select p.full_name, au.email into v_name, v_email from profiles p join auth.users au on au.id = p.id where p.id = p_user;
  if v_email is null then raise exception 'user not found'; end if;
  insert into threads (kind, category, subject, student_id, student_name, contact_email, status, last_message_at, last_sender)
  values ('ticket', 'other', left(coalesce(nullif(btrim(p_subject), ''), 'رسالة من فريق Biosyn'), 160), p_user, v_name, lower(v_email), 'pending', now(), 'staff')
  returning id into v_id;
  perform post_message(v_id, p_body);
  return v_id;
end $function$;
revoke all on function public.admin_message_user(uuid, text, text) from public, anon;
grant execute on function public.admin_message_user(uuid, text, text) to authenticated;
