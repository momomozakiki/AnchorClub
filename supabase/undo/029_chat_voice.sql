-- The way back from migrations/029_chat_voice.sql: Supabase -> SQL Editor, paste, Run.
-- Nobody can send voice messages. What phones have stays on them, and what still waits still arrives. To only stop sending, turn off
-- Voice messages in chat under Settings > Features instead.
-- Run this BEFORE the undo of 028.

create or replace function public._chat_file_rule(me uuid, kind text, type text, size integer) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if kind is distinct from 'file' then return public._pt_err('not_valid', 'This can''t be sent.'); end if;
  if not public._chat_files_on(kind) then return public._pt_err('off', 'Photos and documents are turned off right now.'); end if;
  if type in ('image/jpeg', 'image/png', 'image/webp') then
    if coalesce(size, 0) not between 1 and 1048576 then return public._pt_err('not_valid', 'This photo is too large (1 MB at most).'); end if;
  elsif type in ('application/pdf', 'text/plain', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', 'application/vnd.openxmlformats-officedocument.presentationml.presentation') then
    if coalesce(size, 0) not between 1 and 10485760 then return public._pt_err('not_valid', 'This document is too large (10 MB at most).'); end if;
  else return public._pt_err('not_valid', 'This kind of file can''t be sent.');
  end if;
  if (select count(*) from public.chat_facts f where f.sender = me and f.kind = 'file' and f.file is not null and f.at > now() - interval '24 hours') >= 30 then
    return public._pt_err('too_many', 'You can send 30 photos and documents a day.');
  end if;
  return null;
end;
$$;

create or replace function public._chat_file_care(me uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('on', public._chat_files_on('file'), 'rn', public._chat_file_last_removal(),
    'wait', (select coalesce(jsonb_object_agg(q.phone_id, q.n), '{}'::jsonb) from (select n.phone_id, count(*) as n from public.chat_phones p join public.chat_file_needs n on n.phone_id = p.id
        join public.chat_files_waiting f on f.id = n.file_id and f.ready_at is not null
        join public.chat_people m on m.chat_id = f.chat_id and m.person_id = me and m.left_at is null and m.shut_at is null
      where p.person_id = me and p.out_at is null group by n.phone_id) q),
    'asks', (select count(distinct a.message_id) from public.chat_file_asks a join public.chat_facts x on x.id = a.message_id where x.sender = me
      and exists (select 1 from public.chat_phones p where p.person_id = me and p.out_at is null and not (p.id = any (a.cant)))),
    'trash', (select count(*) from public.chat_file_trash t where t.taken_at is null or t.taken_at < now() - interval '1 hour'));
$$;

do $$
declare f text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like '\_chat\_%' or p.proname like 'chat\_%') loop
    execute format('revoke all on function %s from public, anon, service_role', f);
    if f ~ '(^|\.)_chat_' then execute format('revoke all on function %s from authenticated', f); else execute format('grant execute on function %s to authenticated', f); end if;
  end loop;
end $$;

-- Make the Supabase API see the new functions at once.
notify pgrst, 'reload schema';

delete from public.features where key = 'chat_voice';
