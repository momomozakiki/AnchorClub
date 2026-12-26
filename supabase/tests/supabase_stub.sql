-- =====================================================================
-- Test-only stand-in for the parts of Supabase that AnchorClub's SQL uses,
-- so schema.sql and the migrations can be run on a plain local Postgres.
-- NEVER run this on the real Supabase project.
--
-- * roles anon / authenticated / service_role
-- * auth.users, auth.sessions, auth.refresh_tokens (only the columns used)
-- * auth.mfa_factors and auth.jwt(), for step 022 (empty: nobody has two-step login here)
-- * auth.uid(): reads the "request.jwt.claim.sub" setting, which the tests
--   set with  select set_config('request.jwt.claim.sub', '<uuid>', false);
-- * pgcrypto in the "extensions" schema, as on Supabase
-- =====================================================================
do $$ begin create role anon nologin; exception when duplicate_object then null; end $$;
do $$ begin create role authenticated nologin; exception when duplicate_object then null; end $$;
do $$ begin create role service_role nologin bypassrls; exception when duplicate_object then null; end $$;

create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;
grant usage on schema extensions to anon, authenticated, service_role;

create schema if not exists auth;
grant usage on schema auth to anon, authenticated, service_role;

create table if not exists auth.users (
  id                 uuid primary key default gen_random_uuid(),
  email              text unique,
  encrypted_password text,
  email_confirmed_at timestamptz,
  raw_user_meta_data jsonb not null default '{}'::jsonb,
  created_at         timestamptz not null default now()
);

create table if not exists auth.sessions (
  id      uuid primary key default gen_random_uuid(),
  user_id uuid
);

-- Logins by provider, as in Supabase (removed with the user).
create table if not exists auth.identities (
  id      uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  provider text not null default 'email'
);

create table if not exists auth.refresh_tokens (
  id      bigserial primary key,
  user_id text
);

create table if not exists auth.mfa_factors (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null references auth.users (id) on delete cascade,
  friendly_name text,
  status        text not null default 'unverified',
  created_at    timestamptz not null default now()
);

create or replace function auth.jwt() returns jsonb
language sql stable as $$
  select nullif(current_setting('request.jwt.claims', true), '')::jsonb;
$$;

create or replace function auth.uid() returns uuid
language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid;
$$;

grant usage on schema public to anon, authenticated, service_role;
