-- Meta Conversions API match quality: keep the browser's Meta cookies (_fbp / _fbc), IP and user agent for each
-- payment, so the server-side Purchase can be matched to the ad click (not only by hashed email).
-- Written by the buyer's own browser right after the payment row is created; read only by the service role.
-- Rollback: drop function public.save_payment_attribution(uuid, text, text, text); drop table public.payment_attribution;
create table if not exists public.payment_attribution (
  payment_id uuid primary key references public.payments(id) on delete cascade,
  fbp text, fbc text, client_ip text, client_ua text, page_url text,
  created_at timestamptz not null default now()
);
alter table public.payment_attribution enable row level security; -- no policies: service role only

create or replace function public.save_payment_attribution(p_payment uuid, p_fbp text, p_fbc text, p_url text)
returns void language plpgsql security definer set search_path to 'public' as $function$
declare
  v_h json := coalesce(nullif(current_setting('request.headers', true), ''), '{}')::json;
  v_ip text := nullif(btrim(split_part(coalesce(v_h->>'cf-connecting-ip', v_h->>'x-forwarded-for', v_h->>'x-real-ip', ''), ',', 1)), '');
begin
  if auth.uid() is null then return; end if;
  if not exists (select 1 from payments where id = p_payment and user_id = auth.uid()) then return; end if;
  insert into payment_attribution (payment_id, fbp, fbc, client_ip, client_ua, page_url)
  values (p_payment,
          nullif(left(case when p_fbp ~ '^fb\.[0-9]\.[0-9]+\.[0-9]+$' then p_fbp end, 80), ''),
          nullif(left(case when p_fbc ~ '^fb\.[0-9]\.[0-9]+\.[A-Za-z0-9_-]+$' then p_fbc end, 300), ''),
          left(v_ip, 64), left(v_h->>'user-agent', 400),
          nullif(left(case when p_url ~ '^https://' then p_url end, 500), ''))
  on conflict (payment_id) do nothing;
end $function$;
revoke execute on function public.save_payment_attribution(uuid, text, text, text) from public, anon;
grant execute on function public.save_payment_attribution(uuid, text, text, text) to authenticated;
