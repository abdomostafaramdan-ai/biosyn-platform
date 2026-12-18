-- Fawaterk API v3 uses OAuth client credentials (client id + secret) instead of the v2 vendor API key.
-- Adds the two keys to the admin-settable integration keys. Rollback: re-run 0152's definition.
create or replace function public.integration_keys()
returns text[] language sql immutable set search_path to 'public' as $function$
  select array[
    'PAYMOB_SECRET_KEY','PAYMOB_PUBLIC_KEY','PAYMOB_HMAC_SECRET','PAYMOB_INTEGRATION_IDS','FEE_PAYMOB_PCT','FEE_PAYMOB_FIXED',
    'FAWATERK_API_KEY','FAWATERK_CLIENT_ID','FAWATERK_CLIENT_SECRET','FAWATERK_VENDOR_KEY','FAWATERK_BASE_URL','FEE_FAWATERK_PCT','FEE_FAWATERK_FIXED',
    'STRIPE_SECRET_KEY','STRIPE_WEBHOOK_SECRET','FEE_STRIPE_PCT','FEE_STRIPE_FIXED',
    'BUNNY_LIBRARY_ID','BUNNY_TOKEN_KEY','BUNNY_API_KEY','BUNNY_ACCOUNT_KEY','BUNNY_TOKEN_KEYS',
    'RESEND_API_KEY','MAIL_FROM',
    'META_PIXEL_ID','META_CAPI_TOKEN','GA4_ID','META_ADS_TOKEN',
    'GEMINI_API_KEY',
    'CRM_URL','CRM_WOO_SECRET'
  ]::text[];
$function$;
