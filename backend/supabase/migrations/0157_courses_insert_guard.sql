-- Audit 2026-12-18 (High): any signed-in account (students included) could INSERT a course straight through the REST API
-- with status 'published'. The old policy only checked instructor_id = auth.uid(), so the row went live in the public
-- catalogue (course page, sitemap/SEO build) with any title, price, cover and featured instructors.
-- Proven with a rolled-back test as a student: insert (kind 'recorded', status 'published') → allowed, visible as published.
--
-- Nothing in the site inserts courses as an instructor any more (admins use courses_admin; instructors submit
-- course_proposals and accept_course_proposal() creates the course as SECURITY DEFINER), so the instructor policy is kept
-- only for drafts: an instructor may still create a draft/review course of their own, nobody else can insert.
-- courses_inst_update / courses_inst_delete already require status draft|review on both sides (USING doubles as CHECK).
--
-- Rollback:
--   drop policy if exists courses_inst_insert on public.courses;
--   create policy courses_inst_insert on public.courses for insert with check (instructor_id = (select auth.uid()));

drop policy if exists courses_inst_insert on public.courses;
create policy courses_inst_insert on public.courses for insert to authenticated
  with check (
    instructor_id = (select auth.uid())
    and status in ('draft'::course_status, 'review'::course_status)
    and public.my_role()::text = 'instructor'
  );
