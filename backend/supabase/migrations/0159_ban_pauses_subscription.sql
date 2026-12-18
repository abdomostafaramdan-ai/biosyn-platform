-- A ban no longer cancels the subscription. It pauses it (same mechanism as admin_sub_pause: the remaining time is
-- saved in pause_remaining / pause_offset), so the days are not lost while the account is banned.
-- Lifting the ban resumes every subscription that was paused at or after the ban, with exactly the time it had left.
-- Subscriptions paused before the ban (by an admin or the screen-capture auto pause) stay paused.
-- Rollback: re-create apply_user_ban / admin_ban_user from the live definitions before this migration
-- (apply_user_ban cancelled the subscriptions; admin_ban_user only cleared banned_at / banned_until).

create or replace function public.apply_user_ban(p_user uuid, p_reason text, p_by uuid)
returns void language plpgsql security definer set search_path to 'public' as $function$
declare n int;
begin
  perform set_config('biosyn.ban', '1', true);
  update profiles set banned_at = coalesce(banned_at, now()), banned_reason = left(p_reason, 300) where id = p_user;
  perform set_config('biosyn.ban', '', true);
  update subscriptions
     set pause_remaining = ends_at - greatest(starts_at, now()),
         pause_offset = greatest(starts_at - now(), interval '0'),
         starts_at = least(starts_at, now() - interval '1 second'),
         ends_at = now() - interval '1 second', status = 'paused', paused_at = now()
   where user_id = p_user and status = 'active' and ends_at > now();
  get diagnostics n = row_count;
  if n > 0 then
    insert into subscription_events (user_id, action, note, by_user) values (p_user, 'pause', left('حظر: ' || p_reason, 300), p_by);
  end if;
  update auth.users set banned_until = 'infinity' where id = p_user;
end $function$;

create or replace function public.admin_ban_user(p_user uuid, p_ban boolean, p_reason text default null)
returns void language plpgsql security definer set search_path to 'public' as $function$
declare v_ban timestamptz; n int; v_days numeric;
begin
  if not is_admin() then raise exception 'admin only'; end if;
  if p_user = auth.uid() then raise exception 'cannot ban yourself'; end if;
  if (select role::text from profiles where id = p_user) = 'admin' then raise exception 'cannot ban an admin'; end if;
  if p_ban then
    perform apply_user_ban(p_user, coalesce(nullif(btrim(p_reason), ''), 'حظر من الإدارة'), auth.uid());
    return;
  end if;
  select banned_at into v_ban from profiles where id = p_user;
  perform set_config('biosyn.ban', '1', true);
  update profiles set banned_at = null, banned_reason = null where id = p_user;
  perform set_config('biosyn.ban', '', true);
  update auth.users set banned_until = null where id = p_user;
  if v_ban is null then return; end if;
  -- give back the subscriptions this ban paused, with the time they had left
  select round(extract(epoch from sum(pause_remaining)) / 86400, 1) into v_days
    from subscriptions where user_id = p_user and status = 'paused' and paused_at >= v_ban - interval '1 minute';
  update subscriptions
     set starts_at = case when coalesce(pause_offset, interval '0') > interval '0' then now() + pause_offset else starts_at end,
         ends_at = now() + coalesce(pause_offset, interval '0') + coalesce(pause_remaining, interval '0'),
         status = 'active', paused_at = null, pause_offset = null, pause_remaining = null
   where user_id = p_user and status = 'paused' and paused_at >= v_ban - interval '1 minute';
  get diagnostics n = row_count;
  if n > 0 then
    insert into subscription_events (user_id, action, note, by_user) values (p_user, 'resume', 'رفع الحظر', auth.uid());
    perform notify_user(p_user, 'n:unban:' || gen_random_uuid(), 'success', 'تم إعادة تفعيل حسابك',
      'عاد اشتراكك للعمل، والمتبقي ' || coalesce(v_days, 0) || ' يوم.', 'courses.html');
  end if;
end $function$;
