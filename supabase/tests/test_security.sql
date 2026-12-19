-- Rule tests for supabase/migrations/011_security_hardening.sql.
-- Runs on a LOCAL Postgres test database only (see run_security_tests.sh), never the live project.
-- Each check raises an error on failure; psql stops at the first one (ON_ERROR_STOP).

\set QUIET on
\pset tuples_only on
\pset format unaligned
create or replace function pg_temp.expect_error(sql text, label text) returns void language plpgsql as $$
begin
  begin
    execute sql;
  exception when others then
    raise notice 'PASS %  (refused: %)', label, sqlerrm;
    return;
  end;
  raise exception 'FAIL %: it was allowed', label;
end $$;
grant execute on function pg_temp.expect_error(text, text) to public;

create or replace function pg_temp.ok(cond boolean, label text) returns void language plpgsql as $$
begin
  if cond is not true then raise exception 'FAIL %', label; end if;
  raise notice 'PASS %', label;
end $$;
grant execute on function pg_temp.ok(boolean, text) to public;

-- ---------------------------------------------------------------- people
-- A sign-up, the way Supabase Auth adds a user (the trigger makes the profile).
insert into auth.users (id, email, encrypted_password, raw_user_meta_data) values
  ('00000000-0000-0000-0000-00000000000a', 'admin@test.local', 'hash-admin', '{"name":"Ada Admin","phone":"+6511111111","consent":true}'),
  ('00000000-0000-0000-0000-00000000000b', 'bob@test.local',   'hash-temp',  '{"name":"Bob Member","phone":"+6522222222","consent":true}');
update public.profiles set status = 'approved' where email in ('admin@test.local', 'bob@test.local');
update public.profiles set is_admin = true where email = 'admin@test.local';
-- From 013 a type change adds the type's points; as Super Admin, Ada creates them.
update public.profiles set is_super_admin = true where email = 'admin@test.local';
insert into public.promo_codes (id, code, description, discount_type, discount_value, min_tier, is_active)
values ('00000000-0000-0000-0000-0000000000c1', 'SECTEST10', 'Welcome', 'percentage', 10, 'basic', true);

select pg_temp.ok((select count(*) = 2 from public.profiles), 'sign-up trigger still makes profiles');

-- ---------------------------------------------------------------- 1. functions
select pg_temp.ok(not has_function_privilege('anon', 'public.handle_new_user()', 'EXECUTE'), 'visitors cannot call handle_new_user');
select pg_temp.ok(not has_function_privilege('authenticated', 'public.log_member_change()', 'EXECUTE'), 'members cannot call log_member_change');
select pg_temp.ok(not has_function_privilege('authenticated', 'public.stamp_news_post()', 'EXECUTE'), 'members cannot call stamp_news_post');
select pg_temp.ok(not has_function_privilege('authenticated', 'public.guard_member_no()', 'EXECUTE'), 'members cannot call guard_member_no');
select pg_temp.ok(not has_function_privilege('anon', 'public.is_admin()', 'EXECUTE'), 'visitors cannot call is_admin');
select pg_temp.ok(has_function_privilege('authenticated', 'public.is_admin()', 'EXECUTE'), 'members can still call is_admin (row rules need it)');
select pg_temp.ok(not has_function_privilege('authenticated', 'public.record_password_reset(uuid)', 'EXECUTE'), 'members cannot call record_password_reset');
select pg_temp.ok(has_function_privilege('service_role', 'public.record_password_reset(uuid)', 'EXECUTE'), 'the Edge Function key can call record_password_reset');
select pg_temp.ok((select proconfig is not null from pg_proc where oid = 'public._pt_err(text,text)'::regprocedure), '_pt_err has a fixed search_path');

-- ---------------------------------------------------------------- 2-3. table rights
select pg_temp.ok(not has_table_privilege('anon', 'public.profiles', 'SELECT,INSERT,DELETE,TRUNCATE'), 'visitors have no rights on profiles');
select pg_temp.ok(not has_table_privilege('anon', 'public.promo_codes', 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE'), 'visitors have no rights on promo_codes');
select pg_temp.ok(not has_table_privilege('anon', 'public.promo_redemptions', 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE'), 'visitors have no rights on promo_redemptions');
select pg_temp.ok(has_table_privilege('anon', 'public.site_settings', 'SELECT'), 'visitors can still read site_settings');
select pg_temp.ok(not has_table_privilege('authenticated', 'public.promo_codes', 'TRUNCATE'), 'members cannot TRUNCATE promo_codes');
select pg_temp.ok(not has_table_privilege('authenticated', 'public.profiles', 'INSERT'), 'members cannot add profile rows');
select pg_temp.ok(not has_column_privilege('authenticated', 'public.promo_redemptions', 'redeemed_at', 'INSERT'), 'members cannot set redeemed_at');
select pg_temp.ok(not has_column_privilege('authenticated', 'public.password_resets', 'reset_hash', 'SELECT'), 'members cannot read password_resets');

-- ---------------------------------------------------------------- as Bob (member)
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000b', false);

update public.profiles set name = 'Bob Tan' where id = auth.uid();
select pg_temp.ok((select name = 'Bob Tan' from public.profiles where id = auth.uid()), 'member can still change own name (triggers fire)');
select pg_temp.expect_error($$update public.profiles set name = 'Ada (Earth Card ID No. 00000001)' where id = auth.uid()$$, 'name posing as an Earth Card ID No.');
select pg_temp.expect_error(format('update public.profiles set name = %L where id = auth.uid()', 'Bob' || chr(8238) || 'nimdA'), 'name with a text-direction character');
select pg_temp.expect_error(format('update public.profiles set name = %L where id = auth.uid()', 'Bob' || chr(8203) || 'Tan'), 'name with a zero-width space');
select pg_temp.expect_error($$update public.profiles set is_admin = true where id = auth.uid()$$, 'member makes self admin');
select pg_temp.expect_error($$update public.profiles set status = 'approved' where id = auth.uid()$$, 'member changes own status');
select pg_temp.expect_error($$insert into public.profiles (id, email, name, phone) values (gen_random_uuid(), 'x@test.local', 'Xx', '+6533333333')$$, 'member adds a profile row');
select pg_temp.expect_error($$truncate public.promo_codes$$, 'member truncates promo_codes');
select pg_temp.expect_error($$insert into public.promo_redemptions (user_id, promo_id, redeemed_at) values (auth.uid(), '00000000-0000-0000-0000-0000000000c1', '2020-01-01')$$, 'member backdates a redemption');
insert into public.promo_redemptions (user_id, promo_id) values (auth.uid(), '00000000-0000-0000-0000-0000000000c1');
select pg_temp.ok((select count(*) = 1 from public.promo_redemptions), 'member can still redeem a promo');
select pg_temp.expect_error($$delete from public.promo_redemptions$$, 'member deletes a redemption');
select pg_temp.expect_error($$select public.record_password_reset(auth.uid())$$, 'member calls record_password_reset');
select pg_temp.expect_error($$select public.handle_new_user()$$, 'member calls a trigger function');
reset role;
-- Second lock: even if someone later grants UPDATE on every column by mistake.
grant update on public.profiles to authenticated;
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000b', false);
select pg_temp.expect_error($$update public.profiles set is_admin = true where id = auth.uid()$$, 'member makes self admin even with a mistaken UPDATE right');
select pg_temp.expect_error($$update public.profiles set tier = 'gold' where id = auth.uid()$$, 'member raises own tier even with a mistaken UPDATE right');
update public.profiles set phone = '+6522222299' where id = auth.uid();
reset role;
revoke update on public.profiles from authenticated;
grant update (name, phone) on public.profiles to authenticated;
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000b', false);
select pg_temp.ok((select count(*) = 1 from public.profiles), 'member still sees only own profile');
reset role;

-- ---------------------------------------------------------------- as Ada (admin)
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
insert into public.news_posts (title, body) values ('Hello', 'First post');
select pg_temp.ok((select created_by_name = 'Ada Admin' from public.news_posts), 'admin can post News (stamp trigger fires)');
select pg_temp.ok((select count(*) = 2 from public.profiles), 'admin still sees every profile');
select public.set_member_tier('00000000-0000-0000-0000-00000000000b', 'silver');
select public.set_member_type('00000000-0000-0000-0000-00000000000b', 'wind');
select public.set_member_status('00000000-0000-0000-0000-00000000000b', 'approved');
select pg_temp.ok((select tier = 'silver' and membership_type = 'wind' from public.profiles where email = 'bob@test.local'), 'admin buttons still change tier and type (second lock lets them through)');
select pg_temp.expect_error($$update public.profiles set tier = 'gold' where email = 'bob@test.local'$$, 'admin edits a member row directly instead of using the admin buttons');
reset role;

-- ---------------------------------------------------------------- 6. password reset
-- What the Edge Function does: flag, set a temporary password, record its hash.
update public.profiles set must_change_password = true where email = 'bob@test.local';
set role service_role;
select public.record_password_reset('00000000-0000-0000-0000-00000000000b');
reset role;
select pg_temp.ok((select reset_hash = 'hash-temp' from public.password_resets), 'reset records the temporary password hash');

set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000b', false);
select pg_temp.expect_error($$select public.finish_password_change()$$, 'finish password change while still on the temporary password');
reset role;
select pg_temp.ok((select must_change_password from public.profiles where email = 'bob@test.local'), 'flag stays on until a new password is chosen');

update auth.users set encrypted_password = 'hash-new' where email = 'bob@test.local';  -- the member chose a new password
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000b', false);
select public.finish_password_change();
reset role;
select pg_temp.ok((select not must_change_password from public.profiles where email = 'bob@test.local'), 'flag turns off after a new password');
select pg_temp.ok((select count(*) = 0 from public.password_resets), 'reset record is removed');
select pg_temp.ok((select count(*) = 1 from public.member_changes where field = 'password' and new_value = 'changed'), 'password change is logged');

-- A member who was never reset: finish_password_change does nothing and does not fail.
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
select public.finish_password_change();
reset role;

\echo ALL SECURITY TESTS PASSED
