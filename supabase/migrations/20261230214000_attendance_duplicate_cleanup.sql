-- Soft-delete only the empty duplicate attendance for TBC on 2026-12-30.
-- Keeps d37125e0-8711-475c-b261-d59ae60f13f2 (clock-in 17:57).
-- No unique index is added: other tenants still have existing duplicate attendance.
UPDATE public.attendance AS dup
SET deleted_at = now()
WHERE dup.tenant_id = 'e25d49e8-a982-4b25-a73b-088d97e4e8f4'
  AND dup.id = '97c69e80-d92e-45e3-90b1-1daac05e0eac'
  AND dup.employee_id = 'a46e233f-8574-4ca7-ac74-9c4fa6761cf6'
  AND dup.date = DATE '2026-12-30'
  AND dup.deleted_at IS NULL
  AND dup.clock_in IS NULL
  AND dup.clock_out IS NULL
  AND EXISTS (
    SELECT 1 FROM public.attendance AS keep
    WHERE keep.tenant_id = dup.tenant_id
      AND keep.tenant_id = 'e25d49e8-a982-4b25-a73b-088d97e4e8f4'
      AND keep.id = 'd37125e0-8711-475c-b261-d59ae60f13f2'
      AND keep.employee_id = dup.employee_id
      AND keep.date = dup.date
      AND keep.deleted_at IS NULL
      AND keep.clock_in IS NOT NULL
  );
