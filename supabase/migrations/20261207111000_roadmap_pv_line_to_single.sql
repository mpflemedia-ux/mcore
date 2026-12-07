-- System Development: PV line → single PV (completed).
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, 'vouchers', 'completed' from (values
  ('PV: Jadikan PV tunggal dari baris PVD',
   'Butang "Jadikan PV tunggal / Make single PV" pada kad penerima PVD (approver sahaja). RPC pv_line_to_single: PV draf baru (source pvd_split), baris PVD soft delete (deleted_at + voucher_id), total/bilangan/tandatangan wajib dikira semula, tandatangan dibatalkan + pautan dibatalkan bila perlu, notifikasi loceng + push tanpa amaun. Filter deleted_at pada semua pembaca baris PVD.')
) as v(t, d)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed' where title = 'PV: Jadikan PV tunggal dari baris PVD';
