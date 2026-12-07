-- LabX pages log visits/searches anonymously through labx_log(); the security watchdog had closed it to visitors
-- because it was not on the allowlist. It only inserts capped, rate-limited rows (chat_hit per IP).
update security_state set value = value || '["labx_log"]'::jsonb where key = 'anon_fn_allow' and not value ? 'labx_log';
grant execute on function public.labx_log(text, text, text, int, text, text, text, text, int) to anon, authenticated;
