-- One campaign can be allowed past the two-a-week cap, when the owner decides so for that campaign. Off by default; unsubscribed people are still skipped.
-- Rollback: put «if mail_over_cap(r.email)» back in campaign_send_batch and drop the column.
alter table public.email_campaigns add column if not exists ignore_cap boolean not null default false;
do $do$
declare d text := pg_get_functiondef('public.campaign_send_batch(integer)'::regprocedure); a text := 'if mail_over_cap(r.email) then';
begin
  if d like '%ignore_cap%' then return; end if;
  if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then raise exception 'campaign_send_batch anchor'; end if;
  execute replace(d, a, 'if not c.ignore_cap and mail_over_cap(r.email) then');
end $do$;
