-- QA audit: index the course_watch → courses foreign key (Supabase performance advisor)
create index if not exists course_watch_course_id_idx on public.course_watch (course_id);
