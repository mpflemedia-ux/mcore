-- Roadmap: Pelan Percuma bukan percubaan
insert into public.dev_roadmap_items (title, description, module, stage)
select 'Pelan Percuma: buang label percubaan 14 hari',
       'register_tenant(): plan free -> is_trial=false, trial_ends_at=null (pelan lain kekal 14 hari; hardening PR #1207 kekal). Data: tenant aktif pelan Percuma dikemas kini (is_trial=false, trial_ends_at=null). Klien: _shouldShowMyPlanTrial false untuk Free; Pelan Saya papar "Percuma · selamanya" / "Free · forever"; notif-live tiada peringatan "Percubaan tamat" untuk Free; Super Admin lajur Tamat Percubaan "—" untuk Free. Audit: tiada sekatan akses selepas trial tamat (DB/RLS/cron/edge fn).',
       'core', 'completed'
where not exists (select 1 from public.dev_roadmap_items where title = 'Pelan Percuma: buang label percubaan 14 hari');
update public.dev_roadmap_items set stage = 'completed' where title = 'Pelan Percuma: buang label percubaan 14 hari';
