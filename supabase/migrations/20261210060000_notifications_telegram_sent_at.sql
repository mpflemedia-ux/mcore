-- Task 6: server-created notifications reach Telegram exactly once.
-- The browser (NT.notify) stamps telegram_sent_at on rows it sends to Telegram itself; push-send sends unstamped rows
-- (DB triggers / RPCs / jobs) when the user's Telegram channel is on, then stamps them. Soft schema change only.
alter table public.notifications add column if not exists telegram_sent_at timestamptz;
comment on column public.notifications.telegram_sent_at is 'Telegram delivered for this row: stamped by the browser (NT.notify) for rows it sends itself, or by push-send for rows created server-side. Null = not yet sent.';
