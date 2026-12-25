\set k random(1, 50)
\set g random(1, 20)
select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-' || lpad(:k::text, 12, '0'), false) \gset
select public.chat_push(('10000000-0000-4000-8000-' || lpad(:g::text, 12, '0'))::uuid, gen_random_uuid(), 'hello club');
