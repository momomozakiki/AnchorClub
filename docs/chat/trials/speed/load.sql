-- Made-up members and messages: 2,000 people, 200 groups of 50, 1,000,000 facts. Everybody is up to date but for groups 21 to 40,
-- where 100 messages wait in each. Members 1 to 50 share groups 1 to 40.
insert into auth.users(id, email, encrypted_password, raw_user_meta_data)
  select ('00000000-0000-4000-8000-' || lpad(i::text, 12, '0'))::uuid, 'm' || i || '@x.test', 'x',
    jsonb_build_object('name', 'Member ' || i, 'phone', '+60000000000', 'consent', true, 'nationality', 'MY') from generate_series(1, 2000) i;
update public.profiles set status = 'approved';
insert into public.chats select ('10000000-0000-4000-8000-' || lpad(i::text, 12, '0'))::uuid, 'Group ' || i, 5000 from generate_series(1, 200) i;
insert into public.chat_people select ('10000000-0000-4000-8000-' || lpad(g::text, 12, '0'))::uuid,
    ('00000000-0000-4000-8000-' || lpad((case when g <= 40 then k else (g * 37 + k * 13) % 1950 + 51 end)::text, 12, '0'))::uuid
  from generate_series(1, 200) g, generate_series(1, 50) k on conflict do nothing;
insert into public.chat_got select person_id, chat_id, person_id,
  case when right(chat_id::text, 3)::int between 21 and 40 then 4900 else 5000 end from public.chat_people;      -- one phone each
insert into public.chat_facts select c.id, s, gen_random_uuid(), null, now() - (5000 - s) * interval '1 hour', extensions.digest(c.id || ':' || s, 'sha256')
  from public.chats c, generate_series(1, 5000) s;
insert into public.chat_waiting select f.chat_id, f.no, f.id, null, repeat('hello club ', 6), f.at from public.chat_facts f
  where right(f.chat_id::text, 3)::int between 21 and 40 and f.no > 4900;
vacuum analyze;
