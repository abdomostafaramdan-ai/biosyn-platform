-- Instructor demo videos: states reach the request, a lost upload is followed up once, arrived ones are left alone. Leaves nothing behind.
begin;
do $$
declare a uuid; b uuid; c uuid; d uuid; e uuid; tok uuid; n int; lib text := '1'; v text[] := array(select gen_random_uuid()::text from generate_series(1, 4));
  k constant text := 'فيديو الشرح (3 دقائق)';
begin
  insert into signup_demos (video_id, library_id, ip) select x, lib, 'x' from unnest(v) x;
  insert into requests (type, name, email, payload, created_at) values ('instructor_recorded', 'Dr. Sara Ali', 'demo-a@test-biosyn.com', jsonb_build_object(k, 'bunny:1/' || v[1]), now() - interval '4 hours') returning id into a;
  insert into requests (type, name, email, payload, created_at) values ('instructor_recorded', 'B', 'demo-b@test-biosyn.com', jsonb_build_object(k, 'bunny:1/' || v[2]), now() - interval '4 hours') returning id into b;
  insert into requests (type, name, email, payload, created_at) values ('instructor_interactive', 'C', 'demo-c@test-biosyn.com', '{}', now() - interval '1 hour') returning id into c;
  insert into requests (type, name, email, payload, created_at) values ('instructor_recorded', 'D', 'demo-d@test-biosyn.com', jsonb_build_object(k, 'bunny:1/' || v[3]), now() - interval '10 minutes') returning id into d;
  insert into requests (type, name, email, payload, created_at) values ('instructor_interactive', 'B again', 'demo-b@test-biosyn.com', '{}', now() - interval '30 minutes') returning id into e;
  perform demo_state_apply(jsonb_build_array(jsonb_build_object('video_id', v[1], 'state', 'waiting'), jsonb_build_object('video_id', v[2], 'state', 'ready', 'length', 120), jsonb_build_object('video_id', v[3], 'state', 'waiting')));
  assert (select payload->>'حالة الفيديو' from requests where id = a) = 'لم يكتمل الرفع' and (select payload->>'حالة الفيديو' from requests where id = b) = 'جاهز للمشاهدة', 'labels';
  n := demo_nudge(now() - interval '1 day');
  assert exists (select 1 from email_outbox where dedupe_key = 'demo_failed:' || a and body_html like '%مرحبًا Sara،%' and body_html like '%demo-video.html?t=%'), 'stopped upload is followed up';
  assert exists (select 1 from email_outbox where dedupe_key = 'demo_missing:' || c), 'application without a video';
  assert not exists (select 1 from email_outbox where to_email in ('demo-b@test-biosyn.com', 'demo-d@test-biosyn.com') and dedupe_key like 'demo\_%'), 'arrived or still uploading: nothing';
  assert demo_nudge(now() - interval '1 day') = 0, 'once only';
  -- the e-mailed link: page closed after the last byte
  select token into tok from demo_video_invites where request_id = a;
  update demo_video_invites set pending_ref = '1/' || v[4] where token = tok;
  perform demo_state_apply(jsonb_build_array(jsonb_build_object('video_id', v[4], 'state', 'ready', 'length', 90)));
  assert (select payload->>k = 'bunny:1/' || v[4] and payload->>'حالة الفيديو' = 'جاهز للمشاهدة' from requests where id = a), 'attached by the sweep';
  assert demo_arrived('DEMO-A@test-biosyn.com') and not has_function_privilege('anon', 'demo_nudge(timestamptz)', 'execute'), 'arrived; private';
  -- a second sign-up attempt completes the open application instead of vanishing
  insert into auth.users (id, email) values (gen_random_uuid(), 'demo-e@test-biosyn.com') returning id into b;
  insert into requests (type, name, email, user_id, payload) values ('instructor_interactive', 'E', 'demo-e@test-biosyn.com', b, '{"x":"1"}') returning id into c;
  insert into storage.objects (bucket_id, name) values ('applications', b || '/cv-certs.pdf');
  perform set_config('request.jwt.claims', json_build_object('sub', b, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', b::text, true);
  assert apply_instructor('علوم', 'recorded', 'applications/' || b || '/cv-certs.pdf', '1/' || v[3]), 'accepted';
  assert (select payload->>k = 'bunny:1/' || v[3] and payload->>'x' = '1' from requests where id = c) and (select count(*) = 1 from requests where user_id = b), 'completed in place';
  raise notice 'demo videos ok';
end $$;
rollback;
