-- Correct the call-site count in the dialogs roadmap row (53, not 47).
update public.dev_roadmap_items
set description = replace(description, '47 more call sites', '53 more call sites')
where title = 'Native dialogs replaced in patch modules and public pages' and description like '%47 more call sites%';
