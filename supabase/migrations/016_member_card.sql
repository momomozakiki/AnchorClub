-- =====================================================================
-- AnchorClub — member card: display name and card design
-- (run once in Supabase -> SQL Editor, AFTER 015). Safe to re-run.
--
-- A member may choose the name shown to themselves on their card and in the
-- app. It is optional: empty means the registered name (profiles.name).
--
-- A member also chooses a card design. It is stored here, not on the phone, so it
-- follows them to a new phone and to a printed card later.
--
-- Points screens, history, _pt_label and the admin lists deliberately keep the
-- REGISTERED name. A name anyone can change at any moment must never be what a
-- payer reads before confirming, or a member could pose as someone else.
--
-- From this step a member can no longer change their REGISTERED name after
-- joining: it is the name a payer reads before sending points (M2 in
-- docs/reviews/security-check-2026-12.md). Sign-up still stores it; only the
-- database owner (SQL Editor) or the service role changes it. Phone stays
-- editable.
--
-- The only way to set either from the website or app is set_display_name() and
-- set_card_design(). There is no column right for a direct update, so trimming
-- and the element rule can't be skipped. Pending, rejected and frozen members
-- may use them too: they move nothing and grant nothing.
--
-- RUN THIS FILE AGAIN after re-running any of 003-015, schema.sql or any part of
-- them. They can give back the column right on name (003-011, schema.sql) or
-- replace guard_profile_columns() with a version that allows it (011-015).
-- =====================================================================

alter table public.profiles add column if not exists display_name text;
-- The default also fills in the members who already exist.
alter table public.profiles add column if not exists card_design text not null default 'deep_sky';
alter table public.profiles drop constraint if exists profiles_card_design_known;
alter table public.profiles add constraint profiles_card_design_known check (
  card_design in ('deep_sky', 'open_sky', 'my_element', 'clean_white', 'earth_night'));

-- The same rule as the registered name (011), plus trimmed and 1-30 characters.
-- NFKC so that full-width letters or unusual spaces can't spell "Earth Card".
-- The list of invisible characters is longer than 011's because this name is new
-- and has no existing rows to keep valid.
alter table public.profiles drop constraint if exists profiles_display_name_plain;
alter table public.profiles add constraint profiles_display_name_plain check (
  display_name is null or (
    char_length(display_name) between 1 and 30
    and display_name !~ '^[ \u00a0\u1680\u2000-\u200a\u202f\u205f\u3000]|[ \u00a0\u1680\u2000-\u200a\u202f\u205f\u3000]$'
    and display_name !~ '[\u0001-\u001f\u007f-\u009f\u00ad\u034f\u061c\u115f\u1160\u17b4\u17b5\u180e\u200b-\u200f\u2028-\u202e\u2060-\u206f\u3164\ufeff\uffa0\ufff9-\ufffb]'
    and normalize(display_name, NFKC) !~* 'earth\s*card'
  )
);

-- Security definer because members have no update right on this column. It only
-- ever writes the caller's own row (auth.uid()) and only this column.
-- The checks repeat the constraint above to give a readable message.
create or replace function public.set_display_name(new_name text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  n  text;
begin
  if me is null then
    return public._pt_err('not_signed_in', 'Please sign in first.');
  end if;
  n := nullif(btrim(regexp_replace(coalesce(new_name, ''),
         '[\t\n\u000b\f\r \u00a0\u1680\u2000-\u200a\u202f\u205f\u3000]+', ' ', 'g'), ' '), '');
  if char_length(n) > 30 then
    return public._pt_err('too_long', 'Keep your display name to 30 characters.');
  end if;
  if n ~ '[\u0001-\u001f\u007f-\u009f\u00ad\u034f\u061c\u115f\u1160\u17b4\u17b5\u180e\u200b-\u200f\u2028-\u202e\u2060-\u206f\u3164\ufeff\uffa0\ufff9-\ufffb]' then
    return public._pt_err('hidden_characters', 'Please remove the hidden characters from your display name.');
  end if;
  if normalize(n, NFKC) ~* 'earth\s*card' then
    return public._pt_err('reserved_words', 'Your display name can''t contain "Earth Card".');
  end if;
  update public.profiles set display_name = n where id = me;
  if not found then
    return public._pt_err('no_profile', 'We couldn''t find your member account.');
  end if;
  return jsonb_build_object('ok', true, 'display_name', n);
end;
$$;
-- Supabase gives new functions to every API role by default; keep signed-in members only.
revoke execute on function public.set_display_name(text) from public, anon, service_role;
grant  execute on function public.set_display_name(text) to authenticated;

-- Same shape as set_display_name(): only the caller's own row, only this column.
create or replace function public.set_card_design(new_design text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  p  public.profiles;
begin
  if me is null then
    return public._pt_err('not_signed_in', 'Please sign in first.');
  end if;
  if new_design is null
     or new_design not in ('deep_sky', 'open_sky', 'my_element', 'clean_white', 'earth_night') then
    return public._pt_err('bad_design', 'Please choose one of the card designs.');
  end if;
  select * into p from public.profiles where id = me;
  if not found then
    return public._pt_err('no_profile', 'We couldn''t find your member account.');
  end if;
  -- Super Admins have all five elements, so no single one to colour the card (015).
  -- Only checked when choosing: the app shows deep_sky if the element goes away later.
  if new_design = 'my_element' and (p.is_super_admin or p.membership_type is null) then
    return public._pt_err('bad_design', 'Your account has no single element, so please choose another design.');
  end if;
  update public.profiles set card_design = new_design where id = me;
  return jsonb_build_object('ok', true, 'card_design', new_design);
end;
$$;
revoke execute on function public.set_card_design(text) from public, anon, service_role;
grant  execute on function public.set_card_design(text) to authenticated;

-- From the website or app a signed-in member (admins and Super Admins too) may
-- now update only their phone. The table-wide revoke also drops any column right.
revoke update on public.profiles from anon, authenticated;
grant update (phone) on public.profiles to authenticated;

-- Second lock (from 011): even if a column right is granted by mistake later, a
-- direct website request still changes only the phone. The two functions above
-- run as the table owner, so they pass.
create or replace function public.guard_profile_columns() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  if current_user in ('authenticated', 'anon')
     and (new.id, new.name, new.email, new.status, new.is_admin, new.membership_type,
          new.must_change_password, new.registered_at, new.consent_at, new.nationality,
          new.is_super_admin, new.is_developer, new.display_name,
          new.card_design)
         is distinct from
         (old.id, old.name, old.email, old.status, old.is_admin, old.membership_type,
          old.must_change_password, old.registered_at, old.consent_at, old.nationality,
          old.is_super_admin, old.is_developer, old.display_name,
          old.card_design) then
    raise exception 'You can only change your phone here.';
  end if;
  return new;
end;
$$;
revoke execute on function public.guard_profile_columns() from public, anon, authenticated;

-- Make the Supabase API see the new functions at once.
notify pgrst, 'reload schema';
