-- The way back from migrations/032_close_account.sql: Supabase -> SQL Editor, paste, Run.
-- Forgets who asked and which card numbers were deleted. Deleted accounts don't come back. To only stop new requests, turn off
-- "Asking for an account to be deleted" under Settings > Features instead.
-- Run this BEFORE the undo of 031.

drop function if exists public.account_close_do(uuid, bigint);
drop function if exists public.account_closings_list();
drop function if exists public.account_close_stop();
drop function if exists public.account_close_ask(text);
drop function if exists public.account_close_me();
drop table if exists public.account_closings;
drop table if exists public.accounts_closed;
delete from public.role_permissions where perm = 'members.delete';
delete from public.permission_keys where key = 'members.delete';
delete from public.features where key = 'close_account';

notify pgrst, 'reload schema';
