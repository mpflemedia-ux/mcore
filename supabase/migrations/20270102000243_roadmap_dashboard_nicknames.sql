-- Roadmap: fix incorrect nickname matching in Dashboard and Attendance.
insert into public.dev_roadmap_items (title, description, module, stage, completed_at)
select 'Dashboard: fix mislabeled attendance tracker staff nicknames',
       'Dashboard Staff Attendance Tracker, People and Attendance match nicknames by employee ID, so different employees no longer appear under the same nickname. Employees who share a display name show a small distinguishing label.',
       'ui', 'completed', now()
where not exists (select 1 from public.dev_roadmap_items where title = 'Dashboard: fix mislabeled attendance tracker staff nicknames');
update public.dev_roadmap_items set stage = 'completed', completed_at = coalesce(completed_at, now())
where title = 'Dashboard: fix mislabeled attendance tracker staff nicknames';
