-- Optional Meta Ads read token for the ads agent (spend / impressions / clicks / per-ad delivery).
-- Saved from admin → «الحملات الإعلانية» with set_integration_secret; the page only learns whether it is set.
create or replace function public.integration_keys()
returns text[] language sql immutable set search_path to 'public' as $function$
  select array[
    'PAYMOB_SECRET_KEY','PAYMOB_PUBLIC_KEY','PAYMOB_HMAC_SECRET','PAYMOB_INTEGRATION_IDS','FEE_PAYMOB_PCT','FEE_PAYMOB_FIXED',
    'FAWATERK_API_KEY','FAWATERK_VENDOR_KEY','FAWATERK_BASE_URL','FEE_FAWATERK_PCT','FEE_FAWATERK_FIXED',
    'STRIPE_SECRET_KEY','STRIPE_WEBHOOK_SECRET','FEE_STRIPE_PCT','FEE_STRIPE_FIXED',
    'BUNNY_LIBRARY_ID','BUNNY_TOKEN_KEY','BUNNY_API_KEY','BUNNY_ACCOUNT_KEY','BUNNY_TOKEN_KEYS',
    'RESEND_API_KEY','MAIL_FROM',
    'META_PIXEL_ID','META_CAPI_TOKEN','GA4_ID','META_ADS_TOKEN',
    'GEMINI_API_KEY',
    'CRM_URL','CRM_WOO_SECRET'
  ]::text[];
$function$;

create or replace function public.ads_integrations() returns jsonb
language sql stable security definer set search_path = public as $$
  select case when is_staff() then jsonb_build_object(
    'meta_ads', exists (select 1 from integration_secrets where key = 'META_ADS_TOKEN' and value <> ''),
    'gemini',   exists (select 1 from integration_secrets where key = 'GEMINI_API_KEY' and value <> ''),
    'notify',   (select value is not null and value <> '' from app_settings where key = 'notify_email')) end;
$$;
revoke all on function public.ads_integrations() from public, anon;
grant execute on function public.ads_integrations() to authenticated;
