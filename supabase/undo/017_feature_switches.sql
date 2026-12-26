-- The way back from migrations/017_feature_switches.sql: Supabase -> SQL Editor, paste, Run.
-- Every feature is on again for everybody, whatever its switch says, and the switches are gone. No post, code, point
-- or member is touched. The lines the switches wrote in permission_changes stay. 017 can be run again later.
-- The website and the phone app need nothing: without the switches they show every feature, as before 017.

-- As in 014.
create or replace function public._has_perm_as(member uuid, k text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare
  r text := public._role_of(member);
  lk boolean;
begin
  if r is null or not exists (select 1 from public.permission_keys where key = k) then
    return false;
  end if;
  lk := public._perm_lock(r, k);
  if lk is not null then
    return lk;
  end if;
  return coalesce((select granted from public.role_permissions where role = r and perm = k), false);
end;
$$;

-- As in 010 and 015.
drop policy if exists "members read news" on public.news_posts;
create policy "members read news" on public.news_posts
  for select to authenticated using (public.is_approved_member());
drop policy if exists "see eligible promos" on public.promo_codes;
create policy "see eligible promos" on public.promo_codes
  for select to authenticated using (public.has_perm('promos.manage') or (is_active and public._promo_for_me(elements)));

drop function if exists public.feature_set(text, boolean, text);
drop function if exists public.features_list();
delete from public.permission_keys where key = 'features.manage';
alter table public.permission_keys drop column if exists feature;
drop table if exists public.features;

notify pgrst, 'reload schema';
