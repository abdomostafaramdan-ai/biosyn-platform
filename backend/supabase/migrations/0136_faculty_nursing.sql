-- Faculty of Nursing becomes the 9th faculty: allow it wherever a faculty id is checked.
-- (course_faculties has no faculty check; classification rows for nursing were added alongside this change.)
alter table public.courses drop constraint if exists courses_faculty_check;
alter table public.courses add constraint courses_faculty_check check (faculty is null or faculty = any (array[
  'all', 'science', 'biotech', 'pharmacy', 'agriculture', 'medicine', 'veterinary', 'dentistry', 'health_tech', 'nursing']));

alter table public.featured_instructors drop constraint if exists featured_instructors_faculty_check;
alter table public.featured_instructors add constraint featured_instructors_faculty_check check (faculty is null or faculty = any (array[
  'science', 'biotech', 'pharmacy', 'agriculture', 'medicine', 'veterinary', 'dentistry', 'health_tech', 'nursing']));
