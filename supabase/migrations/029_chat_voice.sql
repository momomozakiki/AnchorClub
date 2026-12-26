-- =====================================================================
-- AnchorClub step 029: voice messages in chat, 2 minutes at most.
-- Run it once: Supabase -> SQL Editor, paste, Run. Needs step 028. Running it again changes nothing. The way back: supabase/undo/029_chat_voice.sql
--
-- docs/chat.md section 8 is the plan, docs/chat-voice.md says what is built and why.
--
-- * A voice message is a file, so all of 028 holds for it: locked by the phone that sends it, fetched, checked, and then gone from here.
-- * Here are only its own switch and its own limits: AAC sound, 1 MB, 60 a day. The server can't listen, because the sound is locked. The
--   phone that receives it counts the sound's frames, so its length is never believed.
--
-- RUN THIS FILE AGAIN after re-running 028. The check at the end says so.
-- =====================================================================

insert into public.features (key, label, about, sort) values
  ('chat_voice', 'Voice messages in chat', 'Nobody can send a voice message. What was sent before still arrives and can be played.', 103)
on conflict (key) do update set label = excluded.label, about = excluded.about, sort = excluded.sort;

-- As in 028, plus voice.
create or replace function public._chat_file_rule(me uuid, kind text, type text, size integer) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if kind = 'voice' then
    if not public._chat_files_on(kind) then return public._pt_err('off', 'Voice messages are turned off right now.'); end if;
    if type is distinct from 'audio/aac' then return public._pt_err('not_valid', 'This kind of file can''t be sent.'); end if;
    if coalesce(size, 0) not between 1 and 1048576 then return public._pt_err('not_valid', 'This voice message is too long (2 minutes at most).'); end if;
    if (select count(*) from public.chat_facts f where f.sender = me and f.kind = 'voice' and f.file is not null and f.at > now() - interval '24 hours') >= 60 then
      return public._pt_err('too_many', 'You can send 60 voice messages a day.');
    end if;
    return null;
  end if;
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

-- As in 028, plus the switch, so that the phones show the microphone only while it works.
create or replace function public._chat_file_care(me uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('on', public._chat_files_on('file'), 'voice', public._chat_files_on('voice'), 'rn', public._chat_file_last_removal(),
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

-- The check: every line must say OK. It only reads.
select 'chat knows voice messages' as what, case when public._chat_file_care(null) ? 'voice' and (select prosrc from pg_proc where oid = 'public._chat_file_rule(uuid, text, text, integer)'::regprocedure) like '%audio/aac%' then 'OK' else 'RUN 029 AGAIN' end as result
union all select 'files still work', case when public._chat_care(null) is null or public._chat_care(null) ? 'files' then 'OK' else 'RUN 028, THEN 029 AGAIN' end
union all select 'visitors can''t call the functions', case when not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname ~ '^_?chat_'
    and has_function_privilege('anon', p.oid, 'execute')) then 'OK' else 'RUN 029 AGAIN' end
union all select label, case when is_on then 'OK, on' else 'OK, off' end from public.features where key = 'chat_voice';
