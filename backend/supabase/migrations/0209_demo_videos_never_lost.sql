-- Instructor demo videos: the request is filed before the upload, every upload is followed up, and nobody is lost silently.
-- bunny-upload `sweep_demos` (cron, every 10 minutes) asks Bunny about each unfinished slot and calls demo_state_apply, then demo_nudge.
-- Rollback: select cron.unschedule('demo-sweep'); the added columns are harmless.
alter table public.signup_demos add column if not exists email text, add column if not exists name text,
  add column if not exists state text not null default 'waiting' check (state in ('waiting', 'processing', 'ready', 'broken')),
  add column if not exists length_sec integer, add column if not exists checked_at timestamptz;

-- p_rows: [{"video_id": "...", "state": "ready", "length": 120}]. Keeps the slot, the request and the e-mailed link in step.
create or replace function public.demo_state_apply(p_rows jsonb) returns integer
 language plpgsql security definer set search_path to 'public' as $$
declare r record; n int := 0; v_ref text; v_label text; v_tok uuid;
begin
  for r in select x->>'video_id' vid, x->>'state' st, nullif(x->>'length', '')::numeric::int len from jsonb_array_elements(p_rows) x loop
    update signup_demos set state = r.st, length_sec = coalesce(nullif(r.len, 0), length_sec), checked_at = now() where video_id = r.vid returning library_id || '/' || video_id into v_ref;
    if v_ref is null then continue; end if;
    -- the page was closed right after the last byte: attach the video from here
    if r.st in ('processing', 'ready') then
      select token into v_tok from demo_video_invites where pending_ref = v_ref;
      if v_tok is not null then perform demo_invite_attach(v_tok, v_ref); end if;
    end if;
    v_label := case r.st when 'ready' then 'جاهز للمشاهدة' when 'processing' then 'وصل، ويجري تجهيزه' when 'broken' then 'الملف لا يعمل، مطلوب رفعه من جديد' else 'لم يكتمل الرفع' end;
    update requests set payload = payload || jsonb_build_object('حالة الفيديو', v_label)
     where payload->>'فيديو الشرح (3 دقائق)' = 'bunny:' || v_ref and payload->>'حالة الفيديو' is distinct from v_label;
    n := n + 1;
  end loop;
  return n;
end $$;

-- has this person a demo that arrived?
create or replace function public.demo_arrived(p_email text) returns boolean
 language sql stable security definer set search_path to 'public' as $$
  select exists (select 1 from requests q join signup_demos d on q.payload->>'فيديو الشرح (3 دقائق)' = 'bunny:' || d.library_id || '/' || d.video_id
                  where lower(q.email) = lower(btrim(p_email)) and d.state in ('processing', 'ready'));
$$;

-- one e-mail with a private upload link. kind: failed (the upload stopped) | broken (Bunny could not read the file) | missing (never asked for one)
create or replace function public.demo_invite_mail(p_request uuid, p_kind text, p_test_to text default null) returns boolean
 language plpgsql security definer set search_path to 'public' as $$
declare q requests%rowtype; v_tok uuid; v_first text; v_key text;
begin
  select * into q from requests where id = p_request;
  if not found or not valid_email(btrim(coalesce(q.email, ''))) then return false; end if;
  v_key := case when p_test_to is null then 'demo_' || p_kind || ':' || p_request else 'demo_test:' || gen_random_uuid() end;
  if exists (select 1 from email_outbox where dedupe_key = v_key) then return false; end if;
  insert into demo_video_invites (request_id, email, name) values (q.id, btrim(q.email), q.name) on conflict (request_id) do nothing;
  select token into v_tok from demo_video_invites where request_id = q.id;
  v_first := nullif(regexp_replace(btrim(coalesce(q.name, '')), '^((د|أ|م|dr|prof|eng)\s*\.\s*|(dr|prof|eng)\s+)+', '', 'i'), '');
  v_first := nullif(split_part(coalesce(v_first, ''), ' ', 1), '');
  perform enqueue_email(v_key, coalesce(p_test_to, btrim(q.email)),
    case when p_test_to is null then '' else '[تجربة] ' end || case p_kind when 'missing' then 'خطوة أخيرة لإكمال طلبك كمحاضر في Biosyn Eg' else 'فيديو الشرح لم يصلنا، نرجو رفعه مرة أخرى' end,
    email_html(
      case p_kind when 'missing' then 'أكمل طلبك بفيديو شرح قصير' else 'نحتاج إلى رفع الفيديو مرة أخرى' end,
      array['مرحبًا ' || esc_html(coalesce(v_first, 'بك')) || '،',
        case p_kind
          when 'missing' then 'وصلنا طلبك للانضمام إلى محاضري Biosyn Eg، ونشكرك على اهتمامك. لاستكمال المراجعة، نحتاج إلى فيديو قصير يوضح أسلوبك في الشرح.'
          when 'broken' then 'وصلنا طلبك للانضمام إلى محاضري Biosyn Eg، لكن ملف الفيديو لم يعمل بعد رفعه. نعتذر عن الإزعاج، ونرجو رفعه مرة أخرى بصيغة MP4.'
          else 'وصلتنا محاولتك للتسجيل كمحاضر في Biosyn Eg، لكن رفع الفيديو توقف قبل أن يكتمل بسبب مشكلة في صفحة الرفع لدينا. نعتذر عن ذلك. أصلحنا المشكلة، ونرجو رفع الفيديو مرة أخرى.' end,
        '<b>الفيديو:</b> شرح لأي موضوع في تخصصك، لا يزيد على <b>3 دقائق</b>، بصيغة MP4 أو MOV.',
        '<b>الرفع:</b> من الزر التالي مباشرة، دون تسجيل دخول. إذا انقطع الإنترنت، فافتح الرابط نفسه واختر الملف نفسه، وسيكمل الرفع من حيث توقف.',
        'إذا كان الإنترنت لديك بطيئًا، فصوّر الفيديو بجودة 720p ليصبح حجمه أصغر. الفيديو للمراجعة الداخلية فقط، ولن يُنشر.'],
      'ارفع فيديو الشرح', 'demo-video.html?t=' || v_tok));
  return true;
end $$;

-- the automatic follow-up for applications filed from now on: one e-mail per person, none once a demo has arrived
create or replace function public.demo_nudge(p_since timestamptz default '2027-01-01 19:00+00') returns integer
 language plpgsql security definer set search_path to 'public' as $$
declare r record; n int := 0; v_kind text;
begin
  for r in
    select distinct on (lower(q.email)) q.id, q.email, q.created_at, q.payload->>'فيديو الشرح (3 دقائق)' ref, d.state
      from requests q left join signup_demos d on q.payload->>'فيديو الشرح (3 دقائق)' = 'bunny:' || d.library_id || '/' || d.video_id
      left join profiles p on p.id = q.user_id
     where q.type::text like 'instructor%' and q.status::text in ('new', 'in_review') and q.created_at > p_since and coalesce(p.role::text, 'student') = 'student'
       and valid_email(btrim(coalesce(q.email, ''))) and not is_excluded_email(btrim(q.email))
     order by lower(q.email), q.created_at desc
  loop
    v_kind := case when r.state = 'broken' then 'broken' when r.state = 'waiting' and r.created_at < now() - interval '3 hours' then 'failed'
                   when r.ref is null and r.created_at < now() - interval '15 minutes' then 'missing' end;
    if v_kind is null or demo_arrived(r.email)
       or exists (select 1 from email_outbox where lower(to_email) = lower(btrim(r.email)) and dedupe_key ~ '^demo_(failed|broken|missing|invite):' and created_at > now() - interval '30 days') then continue; end if;
    if demo_invite_mail(r.id, v_kind) then n := n + 1; end if;
  end loop;
  return n;
end $$;

-- an uploaded replacement starts a new check
create or replace function public.demo_invite_attach(p_token uuid, p_ref text) returns boolean
 language plpgsql security definer set search_path to 'public' as $$
declare i demo_video_invites%rowtype;
begin
  select * into i from demo_video_invites where token = p_token for update;
  if not found or i.pending_ref is distinct from p_ref or not instructor_demo_ok(p_ref) then return false; end if;
  update requests set payload = coalesce(payload, '{}'::jsonb)
      || jsonb_build_object('فيديو الشرح (3 دقائق)', 'bunny:' || p_ref, 'حالة الفيديو', 'وصل، ويجري تجهيزه', 'تاريخ رفع الفيديو', to_char(now() at time zone 'Africa/Cairo', 'YYYY-MM-DD HH24:MI'))
    where id = i.request_id;
  update demo_video_invites set uploaded_at = now(), pending_ref = null where token = p_token;
  return true;
end $$;

-- an open application is completed instead of being ignored (it used to drop the new CV and video silently)
create or replace function public.apply_instructor(p_specialty text, p_teach text, p_docs text, p_video text default null) returns boolean
 language plpgsql security definer set search_path to 'public' as $$
declare p profiles%rowtype; v_kind text := case when p_teach = 'interactive' then 'instructor_interactive' else 'instructor_recorded' end; v_email text; v_open uuid; v_new jsonb;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  if not public.instructor_docs_ok(coalesce(p_docs, '')) then raise exception 'cv_required'; end if;
  select * into p from profiles where id = auth.uid();
  if p.role <> 'student' then return false; end if;
  select email into v_email from auth.users where id = auth.uid();
  v_new := jsonb_strip_nulls(jsonb_build_object('التخصص', nullif(left(btrim(coalesce(p_specialty, '')), 200), ''), 'رقم الهاتف', p.phone, 'رقم الواتساب', p.whatsapp,
    'السيرة الذاتية والشهادات', 'file:' || p_docs,
    'فيديو الشرح (3 دقائق)', case when public.instructor_demo_ok(coalesce(p_video, '')) then 'bunny:' || p_video end));
  select id into v_open from requests where user_id = auth.uid() and type::text like 'instructor%' and status::text in ('new', 'in_review') order by created_at desc limit 1;
  if v_open is not null then
    if demo_arrived(v_email) then v_new := v_new - 'فيديو الشرح (3 دقائق)'; end if;
    update requests set payload = (case when v_new ? 'فيديو الشرح (3 دقائق)' then payload - 'حالة الفيديو' else payload end) || v_new where id = v_open;
    return true;
  end if;
  insert into requests (type, user_id, name, email, phone, payload)
  values (v_kind::request_type, auth.uid(), coalesce(nullif(p.full_name, ''), v_email), v_email, p.phone,
    jsonb_build_object('المصدر', 'تسجيل حساب جديد كمحاضر (جوجل)', 'نوع التعاون', case when v_kind = 'instructor_interactive' then 'دورة تفاعلية (مباشرة)' else 'دورة مسجلة' end) || v_new);
  return true;
end $$;

do $$
declare f text;
begin
  foreach f in array array['demo_state_apply(jsonb)', 'demo_arrived(text)', 'demo_invite_mail(uuid,text,text)', 'demo_nudge(timestamptz)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon, authenticated';
    execute 'grant execute on function public.' || f || ' to service_role';
  end loop;
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule(jobid) from cron.job where jobname = 'demo-sweep';
    perform cron.schedule('demo-sweep', '*/10 * * * *', $c$select net.http_post(url := 'https://qdlvvwwlsofcngedoaya.supabase.co/functions/v1/bunny-upload', headers := '{"Content-Type":"application/json"}'::jsonb, body := '{"action":"sweep_demos"}'::jsonb, timeout_milliseconds := 60000)$c$);
  end if;
end $$;
