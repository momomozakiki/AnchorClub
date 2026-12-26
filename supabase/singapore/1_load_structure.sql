-- Singapore move, step 1: build the empty structure (every database step up to 016) in the NEW project
-- anchorclub-sg. The database fetches supabase/schema.sql itself from this public repository, at one fixed
-- commit, checks its fingerprint and runs it, so nobody has to paste 4,800 lines.
-- It refuses a project that already has tables. If anything fails, nothing is changed.
create extension if not exists http with schema extensions;
do $load$
declare
  r extensions.http_response;
begin
  if exists (select 1 from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r') then
    raise exception 'This project already has tables. Is it the right project? Nothing was changed.';
  end if;
  perform extensions.http_set_curlopt('CURLOPT_TIMEOUT_MS', '30000');
  select * into r from extensions.http_get(
    'https://raw.githubusercontent.com/momomozakiki/anchorclub/73849395f71ee2ab8088b343984c6b906da537d9/supabase/schema.sql');
  if r.status <> 200 then
    raise exception 'GitHub answered %. Nothing was changed.', r.status;
  end if;
  if encode(extensions.digest(convert_to(r.content, 'UTF8'), 'sha256'), 'hex')
     <> 'b6cdfc556f2e5bded59776c193b9c39bc4724cf6014f1884767f48b2d680f8b7' then
    raise exception 'The file is not the one that was tested. Nothing was changed.';
  end if;
  execute r.content;
end $load$;
