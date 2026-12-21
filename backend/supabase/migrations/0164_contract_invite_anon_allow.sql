-- The security watchdog closes every new SECURITY DEFINER function to visitors unless it is on security_state.anon_fn_allow.
-- The contract signing link is used without an account, so its three functions are allowed for visitors (owner's
-- request 2026-12-21: the test link showed «تعذّر تحميل العقد» because of this).
-- Rollback: remove the three names from security_state.anon_fn_allow and revoke execute on them from anon.

update security_state
   set value = (select jsonb_agg(distinct x) from jsonb_array_elements_text(coalesce(value, '[]') || '["contract_invite_view","contract_invite_sign","contract_invite_open"]'::jsonb) x)
 where key = 'anon_fn_allow';

grant execute on function public.contract_invite_view(uuid, text, text, text, text, text, text) to anon;
grant execute on function public.contract_invite_sign(uuid, text, text, text, text, text, text, text, text, text, text) to anon;
grant execute on function public.contract_invite_open(text) to anon;
update security_alerts set status = 'resolved' where key in ('anonfn:contract_invite_view', 'anonfn:contract_invite_sign', 'anonfn:contract_invite_open') and status = 'open';
