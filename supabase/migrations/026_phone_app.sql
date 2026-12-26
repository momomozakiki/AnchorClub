-- AnchorClub step 026: the phone app's newest version. The website offers it, and an older app says that there is a newer one.
-- Run it once: Supabase -> SQL Editor, paste, Run. Needs step 025. Running it again changes nothing. The way back: supabase/undo/026_phone_app.sql
--
-- * app_versions  one row for each kind of phone: the newest version, where to get it, and the oldest one that should still be used.
-- * app_info      the website's address, for the links in the app. Empty: the app uses the one it was built with.
-- * Nobody can be locked out by a wrong number here: an app that is too old asks for the update at each start, and can still be used.
-- * Who may change it: whoever may turn features on or off ("features.manage"). Everybody may ask, also before logging in.

create table if not exists public.app_versions (
  platform text primary key check (platform in ('android', 'iphone')),
  version  text not null check (version ~ '^\d{1,3}\.\d{1,3}\.\d{1,3}$'),
  build    integer not null check (build between 1 and 1000000),
  link     text not null check (link ~ '^https://[^\s<>"'']{4,}$' and char_length(link) <= 500),
  notes    text check (char_length(notes) <= 500),
  print    text check (print ~ '^[0-9a-f]{64}$'),         -- the file's SHA-256, so that a member can check it
  oldest   integer not null default 0 check (oldest >= 0),
  at       timestamptz not null default now(),
  by_email text,
  check (oldest <= build)
);
create table if not exists public.app_info (
  id   boolean primary key default true check (id),       -- one row
  site text check (site ~ '^https://[^\s<>"'']{4,200}/$')
);
insert into public.app_info (id) values (true) on conflict (id) do nothing;
alter table public.app_versions enable row level security;
alter table public.app_info enable row level security;
revoke all on public.app_versions, public.app_info from anon, authenticated;

insert into public.features (key, label, about, sort) values
  ('phone_app', 'Phone app page', 'The website doesn''t offer the phone app, and the app doesn''t say when there is a newer one.', 110)
on conflict (key) do update set label = excluded.label, about = excluded.about, sort = excluded.sort;

-- For the website's page and for the app at its start. build: the app's own number, or null.
create or replace function public.app_newest(platform text, build integer default null) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('ok', true, 'site', (select site from public.app_info where id)) || coalesce((
    select jsonb_build_object('version', v.version, 'build', v.build, 'link', v.link, 'notes', v.notes, 'print', v.print, 'at', v.at,
      'newer', coalesce(app_newest.build < v.build, false), 'too_old', coalesce(app_newest.build < v.oldest, false))
    from public.app_versions v
    where v.platform = app_newest.platform and (select is_on from public.features where key = 'phone_app')), '{}'::jsonb);
$$;

create or replace function public.app_versions_list() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.has_perm('features.manage') then return public._pt_err('not_admin', 'You can''t change this.'); end if;
  return jsonb_build_object('ok', true, 'site', (select site from public.app_info where id), 'versions',
    (select coalesce(jsonb_agg(to_jsonb(v) order by v.platform), '[]'::jsonb) from public.app_versions v));
end;
$$;

-- version null: this kind of phone has no app to offer any more.
create or replace function public.app_version_set(platform text, version text, build integer, link text, notes text, print text, oldest integer) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare was public.app_versions;
begin
  if not public.has_perm('features.manage') then return public._pt_err('not_admin', 'You can''t change this.'); end if;
  if coalesce(app_version_set.platform, '') not in ('android', 'iphone') then return public._pt_err('not_valid', 'Choose Android or iPhone.'); end if;
  if app_version_set.version is null then
    delete from public.app_versions v where v.platform = app_version_set.platform;
    return jsonb_build_object('ok', true);
  end if;
  select * into was from public.app_versions v where v.platform = app_version_set.platform for update;
  if app_version_set.version !~ '^\d{1,3}\.\d{1,3}\.\d{1,3}$' or build is null or build not between 1 and 1000000 then return public._pt_err('not_valid', 'Write the version like 0.13.0, and its number like 14.'); end if;
  if build < was.build then return public._pt_err('not_valid', 'The number must not go down: phones have ' || was.build || ' already.'); end if;
  if coalesce(link, '') !~ '^https://[^\s<>"'']{4,}$' or char_length(link) > 500 then return public._pt_err('not_valid', 'The link must start with https://'); end if;
  if nullif(trim(print), '') is not null and lower(trim(print)) !~ '^[0-9a-f]{64}$' then return public._pt_err('not_valid', 'The SHA-256 has 64 letters and digits. Leave it empty if you don''t have it.'); end if;
  if char_length(notes) > 500 then return public._pt_err('not_valid', 'What is new: 500 characters at most.'); end if;
  if coalesce(oldest, 0) < 0 or coalesce(oldest, 0) > build then return public._pt_err('not_valid', 'The oldest number that is still fine can''t be higher than the newest.'); end if;
  insert into public.app_versions as v (platform, version, build, link, notes, print, oldest, by_email)
  values (app_version_set.platform, app_version_set.version, app_version_set.build, app_version_set.link, nullif(trim(app_version_set.notes), ''), nullif(lower(trim(app_version_set.print)), ''), coalesce(app_version_set.oldest, 0),
    (select email from public.profiles where id = (select auth.uid())))
  on conflict on constraint app_versions_pkey do update set version = excluded.version, build = excluded.build, link = excluded.link, notes = excluded.notes, print = excluded.print, oldest = excluded.oldest, at = now(), by_email = excluded.by_email;
  return jsonb_build_object('ok', true);
end;
$$;

create or replace function public.app_site_set(site text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare t text := nullif(trim(app_site_set.site), '');
begin
  if not public.has_perm('features.manage') then return public._pt_err('not_admin', 'You can''t change this.'); end if;
  if t is not null and right(t, 1) <> '/' then t := t || '/'; end if;
  if t is not null and t !~ '^https://[^\s<>"''#?]{4,200}/$' then return public._pt_err('not_valid', 'The address must start with https://'); end if;
  update public.app_info i set site = t where i.id;
  return jsonb_build_object('ok', true);
end;
$$;

revoke all on function public.app_newest(text, integer), public.app_versions_list(), public.app_version_set(text, text, integer, text, text, text, integer), public.app_site_set(text) from public, anon, authenticated, service_role;
grant execute on function public.app_newest(text, integer) to anon, authenticated;
grant execute on function public.app_versions_list(), public.app_version_set(text, text, integer, text, text, text, integer), public.app_site_set(text) to authenticated;

-- Make the Supabase API see the new functions at once.
notify pgrst, 'reload schema';

-- The check: every line must say OK. It only reads.
select 'everybody can ask for the newest app' as what, case when has_function_privilege('anon', 'public.app_newest(text, integer)', 'execute') then 'OK' else 'RUN 026 AGAIN' end as result
union all select 'only staff can change it', case when not has_function_privilege('anon', 'public.app_version_set(text, text, integer, text, text, text, integer)', 'execute')
  and not has_table_privilege('authenticated', 'public.app_versions', 'select') and not has_table_privilege('anon', 'public.app_info', 'select') then 'OK' else 'RUN 026 AGAIN' end
union all select label, case when is_on then 'OK, on' else 'OK, off' end from public.features where key = 'phone_app';
