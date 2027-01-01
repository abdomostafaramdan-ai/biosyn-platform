-- The security watchdog closes every new SECURITY DEFINER function to visitors unless it is on security_state.anon_fn_allow.
-- Visitors need these two: track_engage (time on the page) and growth_land (ties an email click to the visit). Both only write, return nothing. Owner approved on 1 Jan 2027.
-- Rollback: remove the two names from security_state.anon_fn_allow and revoke execute on them from anon.
update security_state
   set value = (select jsonb_agg(distinct x) from jsonb_array_elements_text(coalesce(value, '[]') || '["track_engage","growth_land"]'::jsonb) x)
 where key = 'anon_fn_allow';
grant execute on function public.track_engage(jsonb) to anon;
grant execute on function public.growth_land(uuid, text) to anon;
update security_alerts set status = 'resolved' where key in ('anonfn:track_engage', 'anonfn:growth_land') and status = 'open';
