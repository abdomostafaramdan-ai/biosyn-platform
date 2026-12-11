-- 0139: New Year offer (عرض رأس السنة): pay for one year (2,499 EGP), get two years.
-- The offer is a real plan (24 months) that is on sale but NOT listed: it never shows on the pricing page,
-- course pages, SEO data or reminder emails; only the landing page /new-year sells it.
--   plans.listed      false = sold only through its own landing page
--   plans.sale_ends   after this moment quote_price refuses the plan (and a cron switches it off)
-- Discount codes never stack on an unlisted offer plan (a zero-discount instructor code still works).
-- Also: public_settings exposes the TikTok / Snap pixel ids (saved from Admin → Integrations).

alter table public.plans add column if not exists listed boolean not null default true;
alter table public.plans add column if not exists sale_ends timestamptz;

insert into public.plans (code, name, duration_months, price_egp, old_price_egp, intl_price, active, listed, sale_ends)
values ('newyear-2y', 'عرض رأس السنة: سنتان بسعر سنة', 24, 2499, 4998, 200, false, false, '2027-01-01 23:59:59+02')
on conflict (code) do update set name = excluded.name, duration_months = excluded.duration_months, price_egp = excluded.price_egp,
  old_price_egp = excluded.old_price_egp, intl_price = excluded.intl_price, listed = false, sale_ends = excluded.sale_ends;
-- inserted switched off: it goes on sale (active = true) only once the site filters on «listed», so it never flashes on /pricing

-- price guard: an expired sale is not for sale; no discount codes on an unlisted offer
create or replace function public.quote_price(p_user uuid, p_code text, p_purpose pay_purpose, p_plan uuid, p_course uuid)
 returns table(list_price numeric, discount numeric, final numeric, coupon_id uuid)
 language plpgsql stable security definer set search_path to 'public'
as $function$
declare v_list numeric; v_c coupons; v_disc numeric := 0; v_used int; v_offer boolean := false;
begin
  if p_purpose = 'subscription' then
    select price_egp, not listed into v_list, v_offer from plans where id = p_plan and active and (sale_ends is null or now() <= sale_ends);
  elsif p_purpose = 'consultation' then
    select nullif(value,'')::numeric into v_list from app_settings where key = 'consultation_price_egp';
  else
    select price_egp into v_list from courses where id = p_course and kind = 'interactive' and status = 'published';
  end if;
  if v_list is null then raise exception 'item not available'; end if;

  if p_code is not null and btrim(p_code) <> '' then
    select * into v_c from coupons where upper(code) = upper(btrim(p_code));
    if v_c.id is null or not v_c.active then raise exception 'كود الخصم غير صحيح'; end if;
    if v_c.starts_at is not null and now() < v_c.starts_at then raise exception 'كود الخصم لم يبدأ بعد'; end if;
    if v_c.expires_at is not null and now() > v_c.expires_at then raise exception 'كود الخصم منتهي'; end if;
    if v_c.applies_to <> 'any' and v_c.applies_to <> p_purpose::text then raise exception 'الكود لا ينطبق على هذا المنتج'; end if;
    if v_c.plan_id is not null and v_c.plan_id is distinct from p_plan then
      raise exception 'الكود لا ينطبق على هذه الباقة'
        using hint = (select string_agg(name, '، ' order by duration_months) from plans where id = v_c.plan_id);
    end if;
    if v_c.plan_ids is not null and (p_plan is null or not (p_plan = any(v_c.plan_ids))) then
      raise exception 'الكود لا ينطبق على هذه الباقة'
        using hint = (select string_agg(name, '، ' order by duration_months) from plans where id = any(v_c.plan_ids));
    end if;
    if v_c.course_id is not null and v_c.course_id is distinct from p_course then raise exception 'الكود لا ينطبق على هذه الدورة'; end if;
    select count(*) into v_used from payments pp where pp.coupon_id = v_c.id
       and (pp.status = 'paid' or (pp.status = 'pending' and pp.created_at > now() - interval '20 minutes' and pp.user_id is distinct from p_user));
    if v_c.max_redemptions is not null and v_used >= v_c.max_redemptions then raise exception 'انتهت مرات استخدام الكود'; end if;
    if p_user is not null and exists (select 1 from payments pp where pp.coupon_id = v_c.id and pp.user_id = p_user and pp.status = 'paid') then
      raise exception 'استخدمت هذا الكود من قبل';
    end if;
    v_disc := case when v_c.percent_off is not null then round(v_list * v_c.percent_off / 100.0, 0)
                   else least(v_c.amount_off_egp, v_list) end;
    if v_offer and coalesce(v_disc, 0) > 0 then raise exception 'أكواد الخصم لا تُستخدم مع هذا العرض، فسعره مخفّض بالفعل'; end if;
  end if;
  return query select v_list, v_disc, v_list - v_disc, v_c.id;
end $function$;

-- reminders and SEO only ever talk about listed plans
do $$
declare d text;
begin
  d := pg_get_functiondef('public.enqueue_expiry_reminders()'::regprocedure);
  d := replace(d, 'from plans where active and duration_months > 1', 'from plans where active and listed and duration_months > 1');
  execute d;
  d := pg_get_functiondef('public.seo_fingerprint()'::regprocedure);
  d := replace(d, 'from plans where active)', 'from plans where active and listed)');
  execute d;
end $$;

-- the offer switches itself off at the end of 1 January 2027 (Cairo) = 22:00 UTC
select cron.unschedule('newyear-off') where exists (select 1 from cron.job where jobname = 'newyear-off');
select cron.schedule('newyear-off', '1 22 1 1 *', $$update public.plans set active = false where code = 'newyear-2y' and sale_ends < now(); select cron.unschedule('newyear-off');$$);

-- TikTok / Snap pixel ids for the browser (same place as the Meta pixel)
create or replace function public.public_settings()
 returns json language sql stable security definer set search_path to 'public'
as $function$
  select json_build_object(
    'instapay', (select nullif(value,'') from app_settings where key = 'instapay_handle'),
    'vodafone_cash', (select nullif(value,'') from app_settings where key = 'vodafone_cash_number'),
    'paypal', (select nullif(value,'') from app_settings where key = 'paypal_me'),
    'consultation_price', (select nullif(value,'')::numeric from app_settings where key = 'consultation_price_egp'),
    'consultation_intl', (select nullif(value,'')::numeric from app_settings where key = 'consultation_intl_price'),
    'gateways', (select coalesce(json_agg(g), '[]'::json) from (values ('paymob','PAYMOB_SECRET_KEY'), ('fawaterk','FAWATERK_API_KEY'), ('stripe','STRIPE_SECRET_KEY')) v(g, k)
                  where exists (select 1 from integration_secrets s where s.key = v.k)),
    'support_chat', exists (select 1 from integration_secrets where key = 'GEMINI_API_KEY'),
    'meta_pixel', (select value from integration_secrets where key = 'META_PIXEL_ID'),
    'tiktok_pixel', (select value from integration_secrets where key = 'TIKTOK_PIXEL_ID'),
    'snap_pixel', (select value from integration_secrets where key = 'SNAP_PIXEL_ID'),
    'ga4', (select value from integration_secrets where key = 'GA4_ID'));
$function$;

-- (applied later) the offer popup in site_content.promo_popup also switches off with the offer
select cron.schedule('newyear-off', '1 22 1 1 *', $$update public.plans set active = false where code = 'newyear-2y' and sale_ends < now(); update public.site_content set data = jsonb_set(data, '{on}', 'false') where key = 'promo_popup' and data->>'cta_url' like '%new-year%'; select cron.unschedule('newyear-off');$$);
