-- =====================================================================
-- AnchorClub — an on/off switch for each feature
-- (run once in Supabase -> SQL Editor, AFTER 016). Safe to re-run: a switch
-- somebody already changed keeps its position.
--
-- How it works: a permission may belong to a feature (permission_keys.feature).
-- While the feature is off, has_perm() says no for that permission to everybody,
-- the Developer included. So the row rules and functions refuse it, and
-- my_permissions() leaves it out, which is how the website and the phone app
-- (0.3.0 and later) know to hide it. Nothing is deleted.
--
-- Adding a feature later: one row in features, and set permission_keys.feature on
-- the permission a MEMBER needs to use it. Don't link the permission staff use to
-- prepare it (such as news.post), so they can get it ready while it is off.
--
-- Every switch starts ON (the owner's choice for testing, 26 Dec 2026).
--
-- Points between members: turning it off stops new Send codes and paying another
-- member at once. A Send code made before may still be collected until it expires
-- (30 minutes unless changed), or its maker cancels it. Top-ups go on. To stop ALL
-- points by QR, use "Pause all transfers" (point_settings.transfers_enabled).
--
-- RUN THIS FILE AGAIN after re-running any earlier step: 010 and 015 put back rules
-- that don't know the switches. The check at the end of the migration says so.
-- =====================================================================

create table if not exists public.features (
  key              text primary key check (key ~ '^[a-z_]+$'),
  label            text not null,
  about            text not null,             -- what members lose while it is off
  sort             integer not null,
  is_on            boolean not null default true,
  updated_at       timestamptz,               -- null: never changed
  updated_by_email text
);
alter table public.features enable row level security;
-- No policies and no rights: read and changed only through the functions below.
revoke all on public.features from anon, authenticated;

insert into public.features (key, label, about, sort) values
  ('news',   'News',      'Members can''t see News. Staff can still write posts.',            10),
  ('offers', 'My offers', 'Members can''t see or redeem promo codes. Staff can still prepare them.', 20),
  ('points_between_members', 'Points between members',
   'Nobody can send points to another member. Top-ups and balances go on.',                     30)
on conflict (key) do update set label = excluded.label, about = excluded.about, sort = excluded.sort;

alter table public.permission_keys add column if not exists feature text references public.features (key);
update public.permission_keys k set feature = v.feature
from (values ('news.read', 'news'), ('offers.use', 'offers'), ('points.send', 'points_between_members')) v(key, feature)
where k.key = v.key;

-- Who may use the switches: the Developer and Super Admins at first (Settings > Permissions).
insert into public.permission_keys (key, grp, label, sort, default_super_admin, default_admin, default_member) values
  ('features.manage', 'settings', 'Turn features on or off', 525, true, false, false)
on conflict (key) do update set grp = excluded.grp, label = excluded.label, sort = excluded.sort,
  default_super_admin = excluded.default_super_admin, default_admin = excluded.default_admin,
  default_member = excluded.default_member;
insert into public.role_permissions (role, perm, granted) values
  ('super_admin', 'features.manage', true), ('admin', 'features.manage', false), ('member', 'features.manage', false)
on conflict (role, perm) do nothing;

-- As in 014, plus the switch, which comes before the locks: off is off for the Developer too.
create or replace function public._has_perm_as(member uuid, k text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare
  r text := public._role_of(member);
  switched_on boolean;
  lk boolean;
begin
  if r is null then
    return false;
  end if;
  select coalesce(f.is_on, true) into switched_on
  from public.permission_keys p left join public.features f on f.key = p.feature
  where p.key = k;
  if not found or not switched_on then
    return false;
  end if;
  lk := public._perm_lock(r, k);
  if lk is not null then
    return lk;
  end if;
  return coalesce((select granted from public.role_permissions where role = r and perm = k), false);
end;
$$;

-- The row rules that let members read without asking for the permission until now.
-- (select ...) makes Postgres ask once for the whole list instead of once for each row.
drop policy if exists "members read news" on public.news_posts;
create policy "members read news" on public.news_posts
  for select to authenticated using (
    (select public.has_perm('news.read')) or (select public.has_perm('news.post')) or (select public.has_perm('news.edit')));

drop policy if exists "see eligible promos" on public.promo_codes;
create policy "see eligible promos" on public.promo_codes
  for select to authenticated using (
    (select public.has_perm('promos.manage'))
    or ((select public.has_perm('offers.use')) and is_active and public._promo_for_me(elements)));

-- The switches, for Settings > Features. reason: why it was changed the last time.
create or replace function public.features_list() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if not public.has_perm('features.manage') then
    return public._pt_err('not_admin', 'You don''t have permission to turn features on or off.');
  end if;
  return jsonb_build_object('ok', true, 'features', (
    select coalesce(jsonb_agg(jsonb_build_object(
      'key', f.key, 'label', f.label, 'about', f.about, 'on', f.is_on,
      'changed_at', f.updated_at, 'changed_by', f.updated_by_email,
      'reason', (select c.reason from public.permission_changes c
                 where c.role = 'feature' and c.perm = f.key order by c.id desc limit 1))
      order by f.sort, f.key), '[]'::jsonb)
    from public.features f));
end;
$$;

-- Turns one feature on or off. Written to permission_changes, with 'feature' as the role.
create or replace function public.feature_set(feature_key text, turn_on boolean, reason text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  mail text := (select email from public.profiles where id = me);
  was boolean;
begin
  if not public.has_perm('features.manage') then
    return public._pt_err('not_admin', 'You don''t have permission to turn features on or off.');
  end if;
  if reason is null or char_length(trim(reason)) < 3 or char_length(reason) > 200 then
    return public._pt_err('bad_reason', 'Give a reason (3 to 200 characters).');
  end if;
  select is_on into was from public.features where key = feature_key for update;
  if not found or turn_on is null then
    return public._pt_err('not_found', 'Unknown feature.');
  end if;
  if was <> turn_on then
    update public.features set is_on = turn_on, updated_at = now(), updated_by_email = mail where key = feature_key;
    insert into public.permission_changes (changed_by, changed_by_email, role, perm, old_value, new_value, reason)
    values (me, mail, 'feature', feature_key, was, turn_on, trim(reason));
  end if;
  return jsonb_build_object('ok', true, 'on', turn_on, 'changed', was <> turn_on);
end;
$$;

revoke all on function public._has_perm_as(uuid, text) from public, anon, authenticated;
revoke all on function public.features_list() from public, anon, service_role;
revoke all on function public.feature_set(text, boolean, text) from public, anon, service_role;
grant execute on function public.features_list() to authenticated;
grant execute on function public.feature_set(text, boolean, text) to authenticated;

-- Make the Supabase API see the new functions at once.
notify pgrst, 'reload schema';

-- The check: every line must say OK. It only reads.
select 'switches in the permission check' as what,
  case when pg_get_functiondef('public._has_perm_as(uuid, text)'::regprocedure) like '%switched_on%' then 'OK' else 'RUN 017 AGAIN' end as result
union all select 'News rule', case when (select qual from pg_policies where schemaname = 'public' and policyname = 'members read news') like '%news.read%' then 'OK' else 'RUN 017 AGAIN' end
union all select 'Offers rule', case when (select qual from pg_policies where schemaname = 'public' and policyname = 'see eligible promos') like '%offers.use%' then 'OK' else 'RUN 017 AGAIN' end
union all select label, case when is_on then 'OK, on' else 'OK, off' end from public.features;
