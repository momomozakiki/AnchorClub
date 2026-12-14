-- =====================================================================
-- AnchorClub — site settings (run once in Supabase -> SQL Editor).
-- Already included in supabase/schema.sql for new installs. Safe to re-run.
--
-- One-row settings table for values the admin edits on the Admin page,
-- starting with the business WhatsApp number. Everyone (even visitors who
-- are not logged in) can READ it, because the Join button and footer need
-- it; only admins can CHANGE it.
-- =====================================================================
create table if not exists public.site_settings (
  id              boolean primary key default true check (id),   -- forces a single row
  whatsapp_number text not null check (whatsapp_number ~ '^[1-9][0-9]{7,14}$'),
  updated_at      timestamptz not null default now()
);

insert into public.site_settings (id, whatsapp_number) values (true, '6582792132')
on conflict (id) do nothing;

alter table public.site_settings enable row level security;

drop policy if exists "anyone can read settings" on public.site_settings;
create policy "anyone can read settings" on public.site_settings
  for select to anon, authenticated using (true);

drop policy if exists "admins update settings" on public.site_settings;
create policy "admins update settings" on public.site_settings
  for update to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- Read + update only; nobody may add or delete the settings row via the API.
revoke all on public.site_settings from anon, authenticated;
grant select on public.site_settings to anon, authenticated;
grant update (whatsapp_number, updated_at) on public.site_settings to authenticated;
