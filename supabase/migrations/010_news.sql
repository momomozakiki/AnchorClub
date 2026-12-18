-- =====================================================================
-- AnchorClub — News & Affairs 多管闲事: announcements from admins
-- (run once in Supabase -> SQL Editor). Already included in
-- supabase/schema.sql for new installs. Safe to re-run.
--
-- * Approved members read the posts on the News page.
-- * Only admins can post, edit, pin or delete them.
-- * Visitors who aren't logged in, and members still waiting for
--   approval, see nothing.
-- * Who posted and when is filled in by the database, never by the
--   website, so nobody can post in another admin's name or change the
--   date of a post.
-- * Posts are plain text. The website shows them as text and turns
--   web addresses into links; no HTML from a post is ever run.
-- =====================================================================

create table if not exists public.news_posts (
  id              uuid primary key default gen_random_uuid(),
  title           text not null check (char_length(btrim(title)) between 1 and 120),
  body            text not null check (char_length(btrim(body)) between 1 and 5000),
  pinned          boolean not null default false,
  created_at      timestamptz not null default now(),
  created_by      uuid references public.profiles (id) on delete set null,
  created_by_name text,
  updated_at      timestamptz,
  updated_by_name text
);

create index if not exists news_posts_order on public.news_posts (pinned desc, created_at desc);

-- True for a logged-in member whose membership is approved.
create or replace function public.is_approved_member() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select status = 'approved' from public.profiles where id = auth.uid()), false);
$$;

revoke execute on function public.is_approved_member() from public, anon;
grant execute on function public.is_approved_member() to authenticated;

-- The database fills in who posted or edited, and when.
create or replace function public.stamp_news_post() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  who_name text := (select name from public.profiles where id = auth.uid());
begin
  new.title := btrim(new.title);
  new.body := btrim(new.body);
  if tg_op = 'INSERT' then
    new.created_at := now();
    new.created_by := auth.uid();
    new.created_by_name := who_name;
    new.updated_at := null;
    new.updated_by_name := null;
  else
    new.id := old.id;
    new.created_at := old.created_at;
    -- Kept as it was, except that removing the poster's account clears it (on delete set null).
    if new.created_by is not null then new.created_by := old.created_by; end if;
    new.created_by_name := old.created_by_name;
    if (new.title, new.body) is distinct from (old.title, old.body) then
      new.updated_at := now();
      new.updated_by_name := who_name;
    else
      new.updated_at := old.updated_at;
      new.updated_by_name := old.updated_by_name;
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists stamp_news_post on public.news_posts;
create trigger stamp_news_post
  before insert or update on public.news_posts
  for each row execute function public.stamp_news_post();

alter table public.news_posts enable row level security;

drop policy if exists "members read news" on public.news_posts;
create policy "members read news" on public.news_posts
  for select to authenticated using (public.is_approved_member());

drop policy if exists "admins post news" on public.news_posts;
create policy "admins post news" on public.news_posts
  for insert to authenticated with check (public.is_admin());

drop policy if exists "admins edit news" on public.news_posts;
create policy "admins edit news" on public.news_posts
  for update to authenticated using (public.is_admin()) with check (public.is_admin());

drop policy if exists "admins delete news" on public.news_posts;
create policy "admins delete news" on public.news_posts
  for delete to authenticated using (public.is_admin());

-- Visitors get nothing. Logged-in users may only touch title, body and pinned;
-- the rules above decide who may do what.
revoke all on public.news_posts from anon, authenticated;
grant select, delete on public.news_posts to authenticated;
grant insert (title, body, pinned) on public.news_posts to authenticated;
grant update (title, body, pinned) on public.news_posts to authenticated;
