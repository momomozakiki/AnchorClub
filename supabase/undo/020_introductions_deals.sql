-- The way back from migrations/020_introductions_deals.sql: Supabase -> SQL Editor, paste, Run.
-- Introductions, deal records, their two switches and four permissions are gone for everybody.
-- KEPT, in closed tables that nobody can read from the website or the app: introductions, deals and their history, so running
-- 020 again brings them back. What somebody set for the four permissions and the two switches is not kept.
-- The website and the phone app need nothing: they hide what isn't there.
-- To only stop new ones, don't run this: turn off Introductions or Deal records under Settings > Features.
-- Run this BEFORE the undo of 019, 018 or 017, if those are to go too.

drop function if exists public.introduction_start(jsonb, jsonb, text, jsonb, uuid);
drop function if exists public.introduction_accept(uuid, jsonb);
drop function if exists public.introduction_close(uuid, text);
drop function if exists public.introduction_thank(uuid, text);
drop function if exists public.introductions_me();
drop function if exists public.introductions_mine();
drop function if exists public.introductions_all(text);
drop function if exists public.deal_save(uuid, uuid, integer, jsonb, uuid);
drop function if exists public.deal_answer(uuid, integer, text, text);
drop function if exists public.deals_mine();
drop function if exists public.deals_all(date, date);
drop function if exists public.deal_manage(uuid, integer, text, jsonb);
drop function if exists public._de_view(public.deals, smallint);
drop function if exists public._de_log(public.deals, smallint, text, jsonb, text);
drop function if exists public._de_terms(public.deals);
drop function if exists public._de_day(text);
drop function if exists public._de_amount(text, text);
drop function if exists public._de_text(numeric, text);
drop function if exists public._de_currencies();
drop function if exists public._in_who(jsonb);
drop function if exists public._in_tells(text);
drop function if exists public._in_contact(jsonb);
drop function if exists public._in_state(public.introductions);
drop function if exists public._in_off(text);
drop function if exists public._in_me();

delete from public.permission_keys where key in ('introductions.use', 'introductions.manage', 'deals.use', 'deals.manage');
delete from public.features where key in ('introductions', 'deal_records');

notify pgrst, 'reload schema';

-- The check: every line must say OK. It only reads.
select 'the functions are gone' as what, case when to_regprocedure('public.introductions_mine()') is null and to_regprocedure('public.deals_mine()') is null then 'OK' else 'LOOK AGAIN' end as result
union all select 'the permissions and switches are gone', case when not exists (select 1 from public.permission_keys where key like 'introductions.%' or key like 'deals.%')
  and not exists (select 1 from public.features where key in ('introductions', 'deal_records')) then 'OK' else 'LOOK AGAIN' end
union all select 'the records are kept, closed', case when to_regclass('public.deals') is not null and not has_table_privilege('authenticated', 'public.deals', 'select') then 'OK' else 'LOOK AGAIN' end;
