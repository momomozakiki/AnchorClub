-- Singapore move, step 3: run on the NEW project (anchorclub-sg), after steps 1 and 2.
-- Gets the copy ready. It copies nothing yet. Everything goes into the private schema singapore_move, which
-- the website and app can't reach, and step 8 removes it.
-- It also makes a random one-time key that stays here. Only the key's FINGERPRINT is shown: it is safe to send,
-- because the key can't be worked out from it. Running this again makes a new key.
create extension if not exists http with schema extensions;
create extension if not exists dblink with schema extensions;
drop schema if exists singapore_move cascade;
create schema singapore_move;
revoke all on schema singapore_move from public, anon, authenticated, service_role;
create table singapore_move.key (id boolean primary key default true check (id), value text not null);
insert into singapore_move.key (value) values (encode(extensions.gen_random_bytes(32), 'hex'));

-- What is copied: every login with its password hash, and every member, role, Earth Card ID, promo code, news
-- post, setting, point and change-log line, with the same IDs. The starting values from step 1 are
-- replaced by the old project's own, so promo codes end up the same as there (step 1 leaves none). Not copied: open logins (everyone logs in again) and
-- the repeat-tap and speed counters (point_ops, point_rate).
-- All or nothing. It may run again for a fresh copy, which REPLACES what is in the new project. It refuses
-- if somebody has registered only in the new project, so no new account is lost.
create function singapore_move.load(d jsonb) returns text
language plpgsql set search_path = public as $load$
declare
  copied text[] := array['site_settings', 'profiles', 'promo_codes', 'promo_redemptions', 'member_changes',
    'news_posts', 'password_resets', 'point_settings', 'point_accounts', 'point_pins', 'point_ledger',
    'point_codes', 'point_admin_log', 'role_permissions', 'permission_changes'];  -- parents before children
  t text;
  target text;
  part jsonb;
  cols text;
  missing text;
  n bigint;
  sign_up_step text;
  s record;
begin
  -- Stop rather than leave something behind.
  if jsonb_array_length(d -> 'other_tables') > 0 then
    raise exception 'The old project has tables this copy does not know: %. Nothing was changed.', d -> 'other_tables';
  end if;
  if (d ->> 'two_step_logins')::int > 0 then
    raise exception 'Somebody uses two-step login, which this copy does not move. Nothing was changed.';
  end if;
  if d -> 'permission_keys' is distinct from (select jsonb_agg(k.key order by k.key) from public.permission_keys k) then
    raise exception 'The two projects do not list the same permissions. Nothing was changed.';
  end if;
  select count(*) into n from auth.users u
  where not exists (select 1 from jsonb_array_elements(d -> 'users') o where (o ->> 'id')::uuid = u.id);
  if n > 0 then
    raise exception '% account(s) exist only in the new project and would be lost. Nothing was changed.', n;
  end if;

  -- Our own triggers rest during the copy: they would make a second profile for each login, write new
  -- change-log lines and give new card numbers. They are back on before this ends. Links are still checked.
  sign_up_step := pg_get_functiondef('public.handle_new_user()'::regprocedure);
  execute 'create or replace function public.handle_new_user() returns trigger language plpgsql '
       || 'security definer set search_path = public as $x$ begin return new; end $x$';
  foreach t in array copied loop
    execute format('alter table public.%I disable trigger user', t);
  end loop;

  -- Empty the new project (the starting values from step 1, or an earlier copy).
  delete from public.point_ops;
  delete from public.point_rate;
  for i in reverse array_length(copied, 1) .. 1 loop
    execute format('delete from public.%I', copied[i]);
  end loop;
  delete from auth.users;

  foreach t in array array['auth.users', 'auth.identities'] || copied loop
    if t like 'auth.%' then
      target := t; part := d -> split_part(t, '.', 2);
    else
      target := format('public.%I', t); part := d -> 'tables' -> t;
    end if;
    -- The columns both projects have. Columns the database works out itself are left to it.
    select string_agg(quote_ident(c.attname), ', ') into cols from pg_attribute c
    where c.attrelid = target::regclass and c.attnum > 0 and not c.attisdropped and c.attgenerated = ''
      and exists (select 1 from jsonb_array_elements(part) x where x ? c.attname::text);
    -- A value with no place to go would be lost without a word, so stop.
    select string_agg(distinct f.key, ', ') into missing
    from jsonb_array_elements(part) x cross join lateral jsonb_each(x) f
    where f.value <> 'null'::jsonb and not exists (select 1 from pg_attribute c
      where c.attrelid = target::regclass and c.attnum > 0 and not c.attisdropped and c.attname::text = f.key);
    if missing is not null then
      raise exception 'The new % has no column for: %. Nothing was changed.', target, missing;
    end if;
    if cols is not null then
      execute format('insert into %s (%s) overriding system value select %s from jsonb_populate_recordset(null::%s, $1)',
        target, cols, cols, target) using part;
    end if;
    execute format('select count(*) from %s', target) into n;
    if n <> jsonb_array_length(part) then
      raise exception '%: % rows copied, expected %. Nothing was changed.', target, n, jsonb_array_length(part);
    end if;
  end loop;

  -- New card numbers and log lines carry on after the copied ones.
  for s in select key, value::bigint as last from jsonb_each_text(d -> 'sequences') loop
    perform setval(format('public.%I', s.key)::regclass, s.last, true);
  end loop;

  foreach t in array copied loop
    execute format('alter table public.%I enable trigger user', t);
  end loop;
  execute sign_up_step;
  return format('Copied %s logins, %s members (%s admins) and %s points.', (select count(*) from auth.users),
    (select count(*) from public.profiles), (select count(*) from public.profiles where is_admin),
    (select coalesce(sum(balance), 0) from public.point_accounts));
end $load$;

-- Way A: ask the temporary function from step 4, with the key. No password is typed anywhere.
create function singapore_move.copy_with_key() returns text
language plpgsql set search_path = public as $copy$
declare
  -- Both are public values, the same as in .env.production before the switch.
  old_address text := 'https://eeqctpkymuyeldxgiedi.supabase.co';
  old_publishable_key text := 'sb_publishable_ALhe6z86CKL3ts8b6eHYxw_0cO6K6h0';
  r extensions.http_response;
begin
  perform extensions.http_reset_curlopt();
  perform extensions.http_set_curlopt('CURLOPT_TIMEOUT_MS', '30000');
  select * into r from extensions.http(('POST', old_address || '/rest/v1/rpc/singapore_move_read',
    array[extensions.http_header('apikey', old_publishable_key)], 'application/json',
    (select jsonb_build_object('key', k.value)::text from singapore_move.key k))::extensions.http_request);
  if r.status <> 200 then
    raise exception 'The old project answered % (%). Is step 4 done, with the newest fingerprint, less than an hour ago? Nothing was changed.',
      r.status, left(r.content, 200);
  end if;
  return singapore_move.load(r.content::jsonb);
end $copy$;

-- Way B: read the old project directly, with its database password. Nothing is added to the old project, and the
-- connection there is read-only. A failure comes back as text, not as an error, so that the password isn't
-- written to the error log.
create function singapore_move.copy_with_password(old_connection text) returns text
language plpgsql set search_path = public as $copy$
declare
  d jsonb;
begin
  if old_connection !~ '^postgres(ql)?://postgres\.eeqctpkymuyeldxgiedi:' then
    return 'NOT COPIED: that is not the session pooler address of the old project.';
  end if;
  perform extensions.dblink_connect('old', old_connection || case when old_connection like '%?%' then '&' else '?' end || 'sslmode=require');
  perform extensions.dblink_exec('old', 'begin transaction isolation level repeatable read read only');
  select x.d into d from extensions.dblink('old', $read$
    select jsonb_build_object(
        'users', (select coalesce(jsonb_agg(to_jsonb(u)), '[]') from auth.users u),
        'identities', (select coalesce(jsonb_agg(to_jsonb(i)), '[]') from auth.identities i),
        'two_step_logins', (select count(*) from auth.mfa_factors),
        'permission_keys', (select jsonb_agg(k.key order by k.key) from public.permission_keys k),
        'other_tables', (select coalesce(jsonb_agg(c.relname), '[]') from pg_catalog.pg_class c
          where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p')
            and c.relname::text not in ('site_settings', 'profiles', 'promo_codes', 'promo_redemptions', 'member_changes', 'news_posts', 'password_resets', 'point_settings', 'point_accounts', 'point_pins', 'point_ledger', 'point_codes', 'point_admin_log', 'role_permissions', 'permission_changes', 'permission_keys', 'point_ops', 'point_rate')),
        'sequences', (select jsonb_object_agg(s.sequencename, s.last_value) from pg_catalog.pg_sequences s
          where s.schemaname = 'public' and s.last_value is not null),
        'tables', jsonb_build_object(
          'site_settings', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from public.site_settings x),
          'profiles', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from public.profiles x),
          'promo_codes', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from public.promo_codes x),
          'promo_redemptions', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from public.promo_redemptions x),
          'member_changes', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from public.member_changes x),
          'news_posts', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from public.news_posts x),
          'password_resets', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from public.password_resets x),
          'point_settings', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from public.point_settings x),
          'point_accounts', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from public.point_accounts x),
          'point_pins', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from public.point_pins x),
          'point_ledger', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from public.point_ledger x),
          'point_codes', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from public.point_codes x),
          'point_admin_log', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from public.point_admin_log x),
          'role_permissions', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from public.role_permissions x),
          'permission_changes', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from public.permission_changes x)))
    $read$) as x(d jsonb);
  perform extensions.dblink_disconnect('old');
  return singapore_move.load(d);
exception when others then
  if 'old' = any (extensions.dblink_get_connections()) then perform extensions.dblink_disconnect('old'); end if;
  return 'NOT COPIED, nothing was changed: ' || sqlerrm;
end $copy$;
revoke all on all functions in schema singapore_move from public;

select encode(extensions.digest(value, 'sha256'), 'hex') as fingerprint_for_step_4 from singapore_move.key;
