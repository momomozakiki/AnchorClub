\set k random(51, 2000)
select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-' || lpad(:k::text, 12, '0'), false) \gset
select length(public.chat_pull(auth.uid())::text);
