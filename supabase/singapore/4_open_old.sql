-- Singapore move, step 4: run on the OLD project (Ireland), after putting in the fingerprint from step 3.
-- Adds one temporary function that hands the accounts to whoever has the key from step 3, and to nobody else,
-- for one hour. It changes no member and no other data. Step 7 removes it.
do $open$
declare
  fingerprint text := 'PASTE-THE-FINGERPRINT-FROM-STEP-3';
begin
  if fingerprint !~ '^[0-9a-f]{64}$' then
    raise exception 'Put the 64-character fingerprint from step 3 in first. Nothing was changed.';
  end if;
  execute format($f$
create or replace function public.singapore_move_read(key text) returns jsonb
language plpgsql stable security definer set search_path = '' as $body$
declare
  -- Everything that is copied. Not copied: logins that are open now, repeat-tap and speed counters (point_ops,
  -- point_rate), and the list of permissions, which step 1 already made (it is only compared).
  copied text[] := array['site_settings', 'profiles', 'promo_codes', 'promo_redemptions', 'member_changes',
    'news_posts', 'password_resets', 'point_settings', 'point_accounts', 'point_pins', 'point_ledger',
    'point_codes', 'point_admin_log', 'role_permissions', 'permission_changes'];
  t text;
  part jsonb;
  data jsonb := '{}';
begin
  if now() > %L::timestamptz or key is null
     or encode(sha256(convert_to(key, 'UTF8')), 'hex') is distinct from %L then
    raise exception 'Not allowed.';
  end if;
  foreach t in array copied loop
    execute pg_catalog.format('select coalesce(jsonb_agg(to_jsonb(x)), ''[]'') from public.%%I x', t) into part;
    data := data || jsonb_build_object(t, part);
  end loop;
  return jsonb_build_object(
    'users', (select coalesce(jsonb_agg(to_jsonb(u)), '[]') from auth.users u),
    'identities', (select coalesce(jsonb_agg(to_jsonb(i)), '[]') from auth.identities i),
    'two_step_logins', (select count(*) from auth.mfa_factors),
    'permission_keys', (select jsonb_agg(k.key order by k.key) from public.permission_keys k),
    'other_tables', (select coalesce(jsonb_agg(c.relname), '[]') from pg_catalog.pg_class c
      where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p')
        and c.relname::text <> all (copied || array['permission_keys', 'point_ops', 'point_rate'])),
    'sequences', (select jsonb_object_agg(s.sequencename, s.last_value) from pg_catalog.pg_sequences s
      where s.schemaname = 'public' and s.last_value is not null),
    'tables', data);
end;
$body$;
$f$, now() + interval '1 hour', fingerprint);
end $open$;
revoke all on function public.singapore_move_read(text) from public, authenticated, service_role;
grant execute on function public.singapore_move_read(text) to anon;
notify pgrst, 'reload schema';
select 'Open for one hour, only for the key from step 3. Now run step 5 on the new project.' as result;
