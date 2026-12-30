-- Approved cleanup of duplicate active attendance, followed by a unique daily index.
-- Idempotent. Only soft deletes. Backup contains every column of every affected row.
BEGIN;
SET LOCAL lock_timeout = '10s';
LOCK TABLE public.attendance IN SHARE ROW EXCLUSIVE MODE;

CREATE TABLE IF NOT EXISTS public.attendance_dedupe_backup_20261230 (
  LIKE public.attendance,
  backup_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  kept_id uuid NOT NULL,
  original_row jsonb NOT NULL,
  backed_up_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.attendance_dedupe_backup_20261230 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.attendance_dedupe_backup_20261230 FROM PUBLIC, anon, authenticated;

DROP TABLE IF EXISTS pg_temp.attendance_dedupe_plan;
CREATE TEMP TABLE attendance_dedupe_plan ON COMMIT DROP AS
WITH ranked AS (
  SELECT a.*,
         first_value(a.id) OVER w AS kept_id,
         row_number() OVER w AS rn,
         count(*) OVER (PARTITION BY a.tenant_id, a.employee_id, a.date) AS n
  FROM public.attendance a
  WHERE a.deleted_at IS NULL
    AND a.tenant_id IS NOT NULL
  WINDOW w AS (
    PARTITION BY a.tenant_id, a.employee_id, a.date
    ORDER BY (a.clock_in IS NULL), a.clock_in ASC NULLS LAST, a.created_at ASC NULLS LAST, a.id
  )
)
SELECT * FROM ranked WHERE n > 1;

INSERT INTO public.attendance_dedupe_backup_20261230
  (id, tenant_id, employee_id, date, status, clock_in, clock_out, notes, created_at,
   deleted_at, work_mode, is_late, office_code_entered, geo_lat, geo_lng, clock_out_auto,
   kept_id, original_row)
SELECT a.id, a.tenant_id, a.employee_id, a.date, a.status, a.clock_in, a.clock_out, a.notes, a.created_at,
       a.deleted_at, a.work_mode, a.is_late, a.office_code_entered, a.geo_lat, a.geo_lng, a.clock_out_auto,
       p.kept_id, to_jsonb(a)
FROM public.attendance a
JOIN pg_temp.attendance_dedupe_plan p ON p.id = a.id AND p.tenant_id = a.tenant_id
WHERE a.deleted_at IS NULL;

UPDATE public.attendance k
SET status = COALESCE(NULLIF(k.status, ''),
                  (SELECT o.status FROM pg_temp.attendance_dedupe_plan o
                   WHERE o.tenant_id=k.tenant_id AND o.kept_id=k.id AND o.id<>k.id AND NULLIF(o.status,'') IS NOT NULL
                   ORDER BY o.rn LIMIT 1), k.status),
    clock_out = CASE WHEN k.clock_out IS NOT NULL THEN k.clock_out ELSE
                  (SELECT o.clock_out FROM pg_temp.attendance_dedupe_plan o
                   WHERE o.tenant_id=k.tenant_id AND o.kept_id=k.id AND o.id<>k.id AND o.clock_out IS NOT NULL
                   ORDER BY o.clock_out DESC, o.created_at DESC NULLS LAST, o.id LIMIT 1) END,
    clock_out_auto = CASE
                  WHEN k.clock_out IS NOT NULL THEN k.clock_out_auto
                  WHEN EXISTS (SELECT 1 FROM pg_temp.attendance_dedupe_plan o
                   WHERE o.tenant_id=k.tenant_id AND o.kept_id=k.id AND o.id<>k.id AND o.clock_out IS NOT NULL)
                  THEN (SELECT o.clock_out_auto FROM pg_temp.attendance_dedupe_plan o
                   WHERE o.tenant_id=k.tenant_id AND o.kept_id=k.id AND o.id<>k.id AND o.clock_out IS NOT NULL
                   ORDER BY o.clock_out DESC, o.created_at DESC NULLS LAST, o.id LIMIT 1)
                  ELSE k.clock_out_auto END,
    notes = COALESCE(k.notes, (SELECT o.notes FROM pg_temp.attendance_dedupe_plan o
                  WHERE o.tenant_id=k.tenant_id AND o.kept_id=k.id AND o.id<>k.id AND o.notes IS NOT NULL
                  ORDER BY o.rn LIMIT 1)),
    work_mode = COALESCE(k.work_mode, (SELECT o.work_mode FROM pg_temp.attendance_dedupe_plan o
                  WHERE o.tenant_id=k.tenant_id AND o.kept_id=k.id AND o.id<>k.id AND o.work_mode IS NOT NULL
                  ORDER BY o.rn LIMIT 1)),
    is_late = COALESCE(k.is_late, (SELECT o.is_late FROM pg_temp.attendance_dedupe_plan o
                  WHERE o.tenant_id=k.tenant_id AND o.kept_id=k.id AND o.id<>k.id AND o.is_late IS NOT NULL
                  ORDER BY o.rn LIMIT 1)),
    office_code_entered = COALESCE(k.office_code_entered, (SELECT o.office_code_entered FROM pg_temp.attendance_dedupe_plan o
                  WHERE o.tenant_id=k.tenant_id AND o.kept_id=k.id AND o.id<>k.id AND o.office_code_entered IS NOT NULL
                  ORDER BY o.rn LIMIT 1)),
    geo_lat = CASE WHEN k.geo_lat IS NULL AND k.geo_lng IS NULL THEN
                  (SELECT o.geo_lat FROM pg_temp.attendance_dedupe_plan o
                   WHERE o.tenant_id=k.tenant_id AND o.kept_id=k.id AND o.id<>k.id AND o.geo_lat IS NOT NULL AND o.geo_lng IS NOT NULL
                   ORDER BY o.rn LIMIT 1)
                  ELSE k.geo_lat END,
    geo_lng = CASE WHEN k.geo_lat IS NULL AND k.geo_lng IS NULL THEN
                  (SELECT o.geo_lng FROM pg_temp.attendance_dedupe_plan o
                   WHERE o.tenant_id=k.tenant_id AND o.kept_id=k.id AND o.id<>k.id AND o.geo_lat IS NOT NULL AND o.geo_lng IS NOT NULL
                   ORDER BY o.rn LIMIT 1)
                  ELSE k.geo_lng END,
    created_at = COALESCE(k.created_at, (SELECT o.created_at FROM pg_temp.attendance_dedupe_plan o
                  WHERE o.tenant_id=k.tenant_id AND o.kept_id=k.id AND o.id<>k.id AND o.created_at IS NOT NULL
                  ORDER BY o.rn LIMIT 1))
FROM pg_temp.attendance_dedupe_plan p
WHERE k.id=p.id AND k.tenant_id=p.tenant_id
  AND k.employee_id=p.employee_id AND k.date=p.date
  AND k.deleted_at IS NULL AND p.id=p.kept_id;

UPDATE public.attendance d
SET deleted_at=now()
FROM pg_temp.attendance_dedupe_plan p
WHERE d.id=p.id AND d.tenant_id=p.tenant_id
  AND d.employee_id=p.employee_id AND d.date=p.date
  AND d.deleted_at IS NULL AND p.id<>p.kept_id
  AND EXISTS (
    SELECT 1 FROM public.attendance k
    WHERE k.tenant_id=d.tenant_id AND k.id=p.kept_id
      AND k.employee_id=d.employee_id AND k.date=d.date AND k.deleted_at IS NULL
  );

CREATE UNIQUE INDEX IF NOT EXISTS attendance_tenant_employee_date_active_uidx
  ON public.attendance (tenant_id, employee_id, date)
  WHERE deleted_at IS NULL;

COMMIT;
