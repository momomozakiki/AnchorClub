-- Singapore move, step 7: run on the OLD project (Ireland) as soon as step 6 matches. Removes the temporary function.
drop function if exists public.singapore_move_read(text);
notify pgrst, 'reload schema';
select to_regprocedure('public.singapore_move_read(text)') is null as closed;
