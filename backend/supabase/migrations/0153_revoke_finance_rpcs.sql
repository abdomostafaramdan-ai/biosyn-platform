-- Audit fix: pool_income / payout_by_minutes are SECURITY DEFINER helpers that expose monthly subscription
-- revenue and payout settings. They had no role guard and were executable by any signed-in user.
-- Internal callers (other SECURITY DEFINER functions, service_role) keep working.
-- Rollback: grant execute on function public.pool_income(date), public.payout_by_minutes(date) to authenticated;
revoke execute on function public.pool_income(date) from public, anon, authenticated;
revoke execute on function public.payout_by_minutes(date) from public, anon, authenticated;
