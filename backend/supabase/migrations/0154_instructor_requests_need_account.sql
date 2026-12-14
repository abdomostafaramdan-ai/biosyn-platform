-- Instructor applications (any requests.type starting with 'instructor') now need a signed-in account,
-- so the request is tied to a user and platform replies reach them. Other public forms stay open to visitors.
-- Rollback: recreate the policy without the last condition.
drop policy if exists requests_create on public.requests;
create policy requests_create on public.requests for insert to anon, authenticated
with check (
  not (user_id is distinct from (select auth.uid()))
  and status = 'new'::request_status
  and type <> 'refund'::request_type
  and (type::text not like 'instructor%' or user_id is not null)
);
