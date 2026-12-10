-- Landing "Sebelum vs Selepas" + "Tengok sendiri" (real app screenshots from the DEMO tenant)
-- 1) DEMO tenant only: reorder point = min stock for physical products; services never count as low stock
--    (so the Inventory low-stock card shows a real product, not service items with stock 0).
update public.products p set reorder_point = p.min_stock::int
  from public.tenants t
 where t.id = p.tenant_id and t.code = 'DEMO' and t.is_demo = true and t.deleted_at is null
   and p.product_type = 'product' and p.deleted_at is null;
update public.products p set reorder_point = -1
  from public.tenants t
 where t.id = p.tenant_id and t.code = 'DEMO' and t.is_demo = true and t.deleted_at is null
   and p.product_type = 'service' and p.deleted_at is null;

-- 2) Roadmap
insert into public.dev_roadmap_items (title, description, module, stage)
select 'Landing: Sebelum vs Selepas + Tengok sendiri (screenshot app)',
       'Ganti 3 section (Halangan sebenar, Tiga sebab owner bertukar, Modul yang layak ada) dengan "Sebelum vs selepas M-CORE" (4 baris, kad padat di phone, jadual 2 lajur di desktop) dan "Tengok sendiri" (#modules kekal): 4 screenshot sebenar tenant demo (POS, Inventori, Gaji, Laporan) dalam img/landing/ (WebP + JPEG, <=51 KB), carousel scroll-snap <=900px, grid 4 lajur desktop. Tinggi page 380px BM 13,452 -> 11,820 px.',
       'core', 'completed'
where not exists (select 1 from public.dev_roadmap_items where title = 'Landing: Sebelum vs Selepas + Tengok sendiri (screenshot app)');
update public.dev_roadmap_items set stage = 'completed' where title = 'Landing: Sebelum vs Selepas + Tengok sendiri (screenshot app)';
