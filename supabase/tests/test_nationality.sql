-- Rule tests for supabase/migrations/012_nationality.sql.
-- Runs on a LOCAL Postgres test database only (see run_nationality_tests.sh), never the live project.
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

-- Members who joined before this step (made by the run script) have no nationality yet.
select pg_temp.ok((select count(*) = 2 and bool_and(nationality is null) from public.profiles), 'existing members keep working, nationality empty');

-- ---------------------------------------------------------------- sign-up
insert into auth.users (id, email, encrypted_password, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000c1', 'sg@test.local', 'h', '{"name":"Sia Sg","phone":"+65 8316 6156","consent":true,"nationality":"SG"}'),
  ('00000000-0000-0000-0000-0000000000c2', 'my@test.local', 'h', '{"name":"Mia My","phone":"+60 12 345 6789","consent":true,"nationality":" my "}'),
  ('00000000-0000-0000-0000-0000000000c3', 'old@test.local', 'h', '{"name":"Old Form","phone":"+6599999999","consent":true}'),
  ('00000000-0000-0000-0000-0000000000c4', 'bad@test.local', 'h', '{"name":"Bad Code","phone":"+6599999998","consent":true,"nationality":"Singapore"}');
select pg_temp.ok((select nationality = 'SG' and phone = '+65 8316 6156' from public.profiles where email = 'sg@test.local'), 'sign-up saves nationality and the phone with its country code');
select pg_temp.ok((select nationality = 'MY' from public.profiles where email = 'my@test.local'), 'sign-up tidies the code (spaces, lower case)');
select pg_temp.ok((select nationality is null from public.profiles where email = 'old@test.local'), 'sign-up without nationality still works (older page)');
select pg_temp.ok((select nationality is null from public.profiles where email = 'bad@test.local'), 'a code that is not two letters is saved as empty, sign-up not refused');
select pg_temp.expect_error($$insert into auth.users (id, email, encrypted_password, raw_user_meta_data) values (gen_random_uuid(), 'nc@test.local', 'h', '{"name":"No Consent","phone":"+6599999997","nationality":"SG"}')$$, 'sign-up without consent still refused');
select pg_temp.expect_error($$update public.profiles set nationality = 'Singapore' where email = 'sg@test.local'$$, 'nationality must be two capital letters (table rule)');

-- ---------------------------------------------------------------- rights
select pg_temp.ok(not has_column_privilege('authenticated', 'public.profiles', 'nationality', 'UPDATE'), 'members have no right to update nationality');
select pg_temp.ok(has_column_privilege('authenticated', 'public.profiles', 'nationality', 'SELECT'), 'nationality can be read (row rules decide whose)');
select pg_temp.ok(not has_function_privilege('anon', 'public.set_member_nationality(uuid, text)', 'EXECUTE'), 'visitors cannot call set_member_nationality');
select pg_temp.ok(not has_function_privilege('authenticated', 'public.handle_new_user()', 'EXECUTE'), 'members cannot call handle_new_user');
select pg_temp.ok(not has_function_privilege('authenticated', 'public.log_member_change()', 'EXECUTE'), 'members cannot call log_member_change');

-- ---------------------------------------------------------------- as Bob (member)
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000b', false);
select pg_temp.expect_error($$update public.profiles set nationality = 'SG' where id = auth.uid()$$, 'member sets own nationality directly');
select pg_temp.expect_error($$select public.set_member_nationality(auth.uid(), 'SG')$$, 'member uses the admin nationality button');
update public.profiles set phone = '+65 2222 2299' where id = auth.uid();
select pg_temp.ok((select phone = '+65 2222 2299' from public.profiles where id = auth.uid()), 'member can still change own phone');
select pg_temp.ok((select count(*) = 1 from public.profiles), 'member still sees only own profile');
reset role;
-- Second lock: even with a mistaken UPDATE right on every column.
grant update on public.profiles to authenticated;
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000b', false);
select pg_temp.expect_error($$update public.profiles set nationality = 'SG' where id = auth.uid()$$, 'member sets own nationality even with a mistaken UPDATE right');
reset role;
revoke update on public.profiles from authenticated;
grant update (name, phone) on public.profiles to authenticated;

-- ---------------------------------------------------------------- as Ada (admin)
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
select public.set_member_nationality('00000000-0000-0000-0000-00000000000b', 'id');
select pg_temp.ok((select nationality = 'ID' from public.profiles where email = 'bob@test.local'), 'admin sets nationality');
select public.set_member_nationality('00000000-0000-0000-0000-00000000000b', 'ID');  -- same again: nothing logged
select public.set_member_nationality('00000000-0000-0000-0000-00000000000b', '');
select pg_temp.ok((select nationality is null from public.profiles where email = 'bob@test.local'), 'admin clears nationality');
select pg_temp.expect_error($$select public.set_member_nationality('00000000-0000-0000-0000-00000000000b', 'Indonesia')$$, 'admin gives a name instead of a code');
select pg_temp.expect_error($$select public.set_member_nationality(gen_random_uuid(), 'SG')$$, 'admin picks a member who does not exist');
select pg_temp.expect_error($$update public.profiles set nationality = 'SG' where email = 'bob@test.local'$$, 'admin edits the row directly instead of the button');
select public.set_member_type('00000000-0000-0000-0000-00000000000b', 'wood');
select pg_temp.ok((select membership_type = 'wood' from public.profiles where email = 'bob@test.local'), 'other admin buttons still work');
reset role;
select pg_temp.ok((select count(*) = 2 from public.member_changes where field = 'nationality' and member_email = 'bob@test.local'), 'each real change is in Recent changes (set, then cleared)');
select pg_temp.ok((select changed_by_email = 'admin@test.local' and old_value is null and new_value = 'ID'
                   from public.member_changes where field = 'nationality' order by id limit 1), 'change log names the admin and the values');
select pg_temp.ok((select count(*) = 4 from public.member_changes where field = 'joined' and member_email like '%@test.local' and member_email not in ('admin@test.local', 'bob@test.local')), 'sign-ups still logged');

\echo ALL NATIONALITY TESTS PASSED
