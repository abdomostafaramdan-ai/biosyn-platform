-- Audit 2026-12-18: drop SQL functions that nothing calls any more.
-- Evidence for every function below (checked 2026-12-18):
--   * repo: no reference in docs/ (site JS + HTML), backend/supabase/functions/, scripts/, tests/ (rg -w <name>);
--     the only mentions are historical prose in backend/BACKEND-SPEC.md and the migrations that created them
--   * database: not called by any other function (pg_get_functiondef search), not used by any RLS/storage policy,
--     view, column default, check constraint, trigger or cron.job command
--   * no dynamic RPC names: the only non-literal rpc() call is bunny-upload isRole(fn) with 'is_admin'/'is_staff'
-- No CASCADE: if anything still depends on one of them the migration fails and nothing is dropped.
-- Not touched on purpose: labx_* (called by the separate LabX site), one-off campaign tools (bf_*, biox_wave,
-- wf_final_call, promo_campaign_send, reactivation_blast, send_demo_video_invites) and tmp_newyear_csv (offer runs to
-- 1 Jan 2027) — see the audit report's removal plan.
--
-- Rollback: re-create from the definitions recorded below each drop.

-- Stub since the CV became mandatory; body is `raise exception 'cv_required'`. Site uses apply_instructor().
drop function if exists public.apply_as_instructor(text, text);
-- rollback: create function public.apply_as_instructor(p_specialty text, p_teach text default 'recorded') returns boolean
--   language plpgsql security definer set search_path to 'public' as $$ begin raise exception 'cv_required'; end $$;
--   grant execute on function public.apply_as_instructor(text, text) to authenticated;

-- Stub (raises "refresh and upload a screenshot"); the site uses create_manual_payment_v3(). Not executable by anon/authenticated.
drop function if exists public.create_manual_payment(text, text, text, uuid, text);
-- rollback: create function public.create_manual_payment(p_method text, p_ref text, p_plan_code text default null,
--   p_course uuid default null, p_coupon text default null) returns json language plpgsql security definer
--   set search_path to 'public' as $$ begin raise exception 'حدّث الصفحة وارفع لقطة شاشة للتحويل'; end $$;

-- Old PayPal-only wrapper around v3; not executable by anon/authenticated, no caller.
drop function if exists public.create_manual_payment_v2(text, text, text, uuid, text, uuid, text, numeric);
-- rollback: create function public.create_manual_payment_v2(p_method text, p_ref text, p_plan_code text default null,
--   p_course uuid default null, p_coupon text default null, p_request uuid default null, p_currency text default 'EGP',
--   p_amount_local numeric default null) returns json language plpgsql security definer set search_path to 'public' as $$
--   begin if p_method <> 'paypal' then raise exception 'حدّث الصفحة وارفع لقطة شاشة للتحويل'; end if;
--   return create_manual_payment_v3(p_method, p_ref, null, p_plan_code, p_course, p_coupon, p_request, p_currency, p_amount_local); end $$;
--   grant execute on function public.create_manual_payment_v2(text, text, text, uuid, text, uuid, text, numeric) to service_role;

-- Old name of record_watch(); the player (pages.js) calls record_watch directly.
drop function if exists public.record_progress(uuid, numeric);
-- rollback: create function public.record_progress(p_lecture uuid, p_pct numeric) returns void language plpgsql
--   security definer set search_path to 'public' as $$ begin perform record_watch(p_lecture, p_pct); end $$;
--   grant execute on function public.record_progress(uuid, numeric) to authenticated;

-- Wrapper; teach-wizard.js calls render_contract_id() directly.
drop function if exists public.render_contract(text, uuid);
-- rollback: create function public.render_contract(p_kind text, p_proposal uuid) returns json language sql stable
--   security definer set search_path to 'public' as $$ select render_contract_id(p_kind, p_proposal, 'national_id', null); $$;
--   grant execute on function public.render_contract(text, uuid) to authenticated;

-- The admin integrations page reads key status from the `integrations` edge function (admin.js sb.fn('integrations')).
drop function if exists public.integration_saved();
-- rollback: create function public.integration_saved() returns json language sql stable security definer
--   set search_path to 'public' as $$ select case when is_admin() then coalesce(json_object_agg(key, updated_at), '{}'::json)
--   else null end from integration_secrets; $$;  grant execute on function public.integration_saved() to authenticated;

-- The finance page shows the instructors' reserve from admin_finance() (finance_data → inst_reserve); nothing calls this.
drop function if exists public.admin_pool_reserve();
-- rollback: create function public.admin_pool_reserve() returns json language plpgsql stable security definer
--   set search_path to 'public' as $$
--   declare cur date := date_trunc('month', now())::date; pct numeric; out json;
--   begin
--     if not (is_admin() or is_staff()) then raise exception 'admin only'; end if;
--     pct := coalesce((select instructor_pct from month_pools order by month desc limit 1), 30);
--     select json_build_object('pct', pct, 'this_month', round(pool_income(cur), 2), 'future', round(coalesce(sum(v), 0), 2),
--       'reserve', round(coalesce(sum(v), 0) * pct / 100, 2),
--       'months', coalesce(json_agg(json_build_object('month', m, 'income', round(v, 2)) order by m) filter (where v > 0), '[]'))
--       into out
--       from (select m::date as m, pool_income(m::date) as v
--               from generate_series(cur + interval '1 month', cur + interval '36 months', interval '1 month') m) x;
--     return out;
--   end $$;  grant execute on function public.admin_pool_reserve() to authenticated;

-- Upload readiness is answered by the bunny-upload edge function ({action:'status'}).
drop function if exists public.uploads_ready();
-- rollback: create function public.uploads_ready() returns boolean language sql stable security definer
--   set search_path to 'public' as $$ select exists (select 1 from integration_secrets where key = 'BUNNY_LIBRARY_ID')
--   and exists (select 1 from integration_secrets where key in ('BUNNY_API_KEY','BUNNY_ACCOUNT_KEY')); $$;
--   grant execute on function public.uploads_ready() to anon, authenticated;

-- MFA state is read from the JWT (sb.mfa.aal()) and /auth/v1/user factors in admin.js.
drop function if exists public.my_mfa();
-- rollback: create function public.my_mfa() returns json language sql stable security definer set search_path to 'public' as $$
--   select json_build_object('enrolled', exists (select 1 from auth.mfa_factors f where f.user_id = auth.uid() and f.status = 'verified'),
--   'aal', coalesce(auth.jwt() ->> 'aal', 'aal1')); $$;  grant execute on function public.my_mfa() to authenticated;

-- Superseded by public_settings(), which returns the same two values plus the rest.
drop function if exists public.payment_instructions();
-- rollback: create function public.payment_instructions() returns json language sql stable security definer
--   set search_path to 'public' as $$ select json_build_object(
--   'instapay', (select nullif(value,'') from app_settings where key = 'instapay_handle'),
--   'vodafone_cash', (select nullif(value,'') from app_settings where key = 'vodafone_cash_number')); $$;
--   grant execute on function public.payment_instructions() to anon, authenticated;
