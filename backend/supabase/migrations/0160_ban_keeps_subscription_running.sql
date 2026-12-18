-- Owner's decision (2026-12-18): a ban must not cancel or pause the subscription. The subscription stays as it is and
-- its days keep running during the ban (that is part of the penalty). The ban itself blocks sign-in
-- (auth.users.banned_until) and watching (can_watch_lecture checks profiles.banned_at). Lifting the ban only clears
-- the ban; whatever is left of the subscription works again straight away.
-- Supersedes 0159. Rollback: re-apply 0159 (pause on ban, resume on unban).

create or replace function public.apply_user_ban(p_user uuid, p_reason text, p_by uuid)
returns void language plpgsql security definer set search_path to 'public' as $function$
begin
  perform set_config('biosyn.ban', '1', true);
  update profiles set banned_at = coalesce(banned_at, now()), banned_reason = left(p_reason, 300) where id = p_user;
  perform set_config('biosyn.ban', '', true);
  update auth.users set banned_until = 'infinity' where id = p_user;
end $function$;

create or replace function public.admin_ban_user(p_user uuid, p_ban boolean, p_reason text default null)
returns void language plpgsql security definer set search_path to 'public' as $function$
begin
  if not is_admin() then raise exception 'admin only'; end if;
  if p_user = auth.uid() then raise exception 'cannot ban yourself'; end if;
  if (select role::text from profiles where id = p_user) = 'admin' then raise exception 'cannot ban an admin'; end if;
  if p_ban then
    perform apply_user_ban(p_user, coalesce(nullif(btrim(p_reason), ''), 'حظر من الإدارة'), auth.uid());
  else
    perform set_config('biosyn.ban', '1', true);
    update profiles set banned_at = null, banned_reason = null where id = p_user;
    perform set_config('biosyn.ban', '', true);
    update auth.users set banned_until = null where id = p_user;
  end if;
end $function$;
