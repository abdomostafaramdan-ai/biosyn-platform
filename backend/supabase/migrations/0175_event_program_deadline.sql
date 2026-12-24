-- Owner's request 2026-12-24: the certificate link works for 36 hours only. Someone who signed up before the deadline and
-- confirms the email after it still gets the certificate. Rollback: set closes_at = null.
alter table public.event_programs add column if not exists closes_at timestamptz;

create or replace function public.event_program_info(p_key text) returns json
language sql stable security definer set search_path to 'public' as $$
  select json_build_object('title', title, 'kind', kind, 'starts_at', starts_at, 'ends_at', ends_at, 'hours', hours, 'issued_at', issue_date,
      'open', open and (closes_at is null or closes_at > now()), 'closes_at', closes_at)
    from event_programs where key = btrim(p_key);
$$;

do $do$
declare d text := pg_get_functiondef('public.issue_event_certificate(uuid,text,text,text,text)'::regprocedure); a text := 'if not p.open or (select count(*)';
begin
  if position(a in d) = 0 then raise exception 'anchor not found'; end if;
  execute replace(d, a, 'if p.closes_at <= now() and not exists (select 1 from auth.users u where u.id = p_user and u.raw_user_meta_data->>''cert_key'' = p.key and u.created_at < p.closes_at) then raise exception ''registration closed''; end if;
  ' || a);
end $do$;

update public.event_programs set closes_at = now() + interval '36 hours' where title = 'Research School';
