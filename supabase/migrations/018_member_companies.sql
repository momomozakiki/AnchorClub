-- =====================================================================
-- AnchorClub — member companies and their services
-- (run once in Supabase -> SQL Editor, AFTER 017). Safe to re-run: companies,
-- the switch and the permissions somebody set are kept.
--
-- A member lists a company, staff check it, and other members find it by
-- profession or service and contact it. No points and no payment: a customer
-- pays the company outside the app. docs/member-companies.md has the choices.
--
-- * companies.live   what other members see: the last version staff approved.
-- * companies.draft  what the owner sent and staff haven't approved. The approved
--                    version stays on view meanwhile, so an edit never makes a
--                    company disappear and an unchecked word is never shown.
-- * Contact details are only what the owner typed for this company. Nothing is
--   taken from their member account (profiles.phone, profiles.email).
--   A phone, WhatsApp or email they change, and any contact detail they remove,
--   works at once, without a check.
-- * A company shows only while its owner is an approved member. It is hidden, not
--   deleted, when they are set back or rejected, and deleted with their account.
-- * The tables are closed. Everything goes through the functions below, so the
--   database decides what each person gets, not the screen.
--
-- RUN THIS FILE AGAIN after re-running 014: it puts back a lock that doesn't know
-- companies.use. The check at the end of the file says so.
-- =====================================================================

-- What a company does. words: what else people type when they look for it.
create table if not exists public.company_fields (
  key   text primary key check (key ~ '^[a-z_]+$'),
  label text not null,
  words text not null default '',
  sort  integer not null
);
alter table public.company_fields enable row level security;
revoke all on public.company_fields from anon, authenticated;
insert into public.company_fields (key, label, words, sort) values
  ('accounting',    'Accounting and tax',            'accountant auditor audit bookkeeping bookkeeper gst payroll corporate secretary', 10),
  ('legal',         'Legal',                         'lawyer law firm solicitor advocate contract notary conveyancing', 20),
  ('finance',       'Finance and insurance',         'financial adviser advisor banker bank loan mortgage investment insurance agent', 30),
  ('property',      'Property',                      'real estate agent realtor housing rental landlord valuation facility management', 40),
  ('construction',  'Construction and renovation',   'contractor builder architect interior design designer electrician plumber plumbing aircon', 50),
  ('engineering',   'Engineering and manufacturing', 'engineer factory machine machinery metal parts weighing scale calibration automation', 60),
  ('trading',       'Commodities and trading',       'commodity trader oil fuel diesel metals sugar wholesale buyer seller', 70),
  ('logistics',     'Import, export and logistics',  'shipping freight forwarder forwarding customs warehouse delivery courier transport', 80),
  ('it',            'IT and software',               'computer website web app developer programmer software cyber security cloud ai', 90),
  ('marketing',     'Marketing and media',           'advertising branding social media photographer photography video printing design designer', 100),
  ('consulting',    'Business consulting',           'consultant adviser advisor strategy coach coaching grant company setup incorporation', 110),
  ('hr',            'Staffing and HR',               'recruitment recruiter headhunter manpower maid employment agency payroll', 120),
  ('education',     'Education and training',        'teacher tutor tuition school trainer course translation translator', 130),
  ('health',        'Health and wellness',           'doctor clinic dentist dental physiotherapy tcm medical nurse fitness gym massage', 140),
  ('beauty',        'Beauty and fashion',            'hair hairdresser salon spa nails makeup clothes tailor jewellery', 150),
  ('food',          'Food and drink',                'restaurant catering caterer cafe bakery chef f&b beverage', 160),
  ('retail',        'Shops and online shops',        'retail ecommerce e-commerce gifts supermarket store', 170),
  ('travel',        'Travel and hospitality',        'hotel tour tours travel agent agency flight homestay', 180),
  ('events',        'Events and entertainment',      'event planner wedding music band venue emcee', 190),
  ('automotive',    'Cars and vehicles',             'car motor workshop mechanic garage rental driver', 200),
  ('energy',        'Energy and environment',        'solar electricity recycling waste cleaning cleaner green', 210),
  ('agriculture',   'Farming and fishery',           'farm farmer agriculture plantation fish seafood', 220),
  ('community',     'Charity and community',         'charity church temple social service volunteer ngo', 230),
  ('other',         'Other',                         '', 900)
on conflict (key) do update set label = excluded.label, words = excluded.words, sort = excluded.sort;

create table if not exists public.companies (
  id         uuid primary key default gen_random_uuid(),
  owner_id   uuid not null references public.profiles (id) on delete cascade,
  live       jsonb,
  draft      jsonb,
  -- Of the version the owner sent last: waiting for a check, approved, or returned with a note.
  state      text not null default 'waiting' check (state in ('waiting', 'approved', 'returned')),
  note       text,
  hidden     boolean not null default false,   -- the owner's own choice
  rev        integer not null default 1,       -- goes up with every change, so staff can't approve what they haven't seen
  created_at timestamptz not null default now(),
  sent_at    timestamptz not null default now(),
  checked_at timestamptz,
  checked_by_email text,
  -- Approved means there is something to show and nothing waiting. Otherwise there is a version to check or mend.
  constraint companies_state_fits check ((state = 'approved') = (draft is null) and (state <> 'approved' or live is not null)),
  constraint companies_note_fits  check ((state = 'returned') = (note is not null))
);
create index if not exists companies_owner on public.companies (owner_id);
alter table public.companies enable row level security;
revoke all on public.companies from anon, authenticated;

-- Who did what to a company, for staff. Never the contact details themselves.
create table if not exists public.company_changes (
  id         bigint generated always as identity primary key,
  company_id uuid not null references public.companies (id) on delete cascade,
  changed_at timestamptz not null default now(),
  by_email   text,
  action     text not null check (action in ('sent', 'contact', 'approved', 'returned', 'taken_down', 'hidden', 'shown')),
  note       text
);
create index if not exists company_changes_company on public.company_changes (company_id, id desc);
alter table public.company_changes enable row level security;
revoke all on public.company_changes from anon, authenticated;

-- ---------------------------------------------------------------------------
-- The switch and the two permissions
-- ---------------------------------------------------------------------------
insert into public.features (key, label, about, sort) values
  ('companies', 'Member companies', 'Members can''t see or list companies. Staff can still check them.', 40)
on conflict (key) do update set label = excluded.label, about = excluded.about, sort = excluded.sort;

alter table public.permission_keys drop constraint if exists permission_keys_grp_check;
alter table public.permission_keys add constraint permission_keys_grp_check
  check (grp in ('members', 'points', 'news', 'companies', 'promos', 'chat', 'settings'));
insert into public.permission_keys (key, grp, label, sort, default_super_admin, default_admin, default_member) values
  ('companies.use',   'companies', 'See member companies and list their own',                   350, true, true, true),
  ('companies.check', 'companies', 'Check member companies: approve, send back or take down',   360, true, true, false)
on conflict (key) do update set grp = excluded.grp, label = excluded.label, sort = excluded.sort,
  default_super_admin = excluded.default_super_admin, default_admin = excluded.default_admin,
  default_member = excluded.default_member;
update public.permission_keys set feature = 'companies' where key = 'companies.use';
insert into public.role_permissions (role, perm, granted) values
  ('super_admin', 'companies.use', true),   ('admin', 'companies.use', true),   ('member', 'companies.use', true),
  ('super_admin', 'companies.check', true), ('admin', 'companies.check', true), ('member', 'companies.check', false)
on conflict (role, perm) do nothing;

-- As in 014, but members may also hold companies.use.
create or replace function public._perm_lock(r text, k text) returns boolean
language sql immutable set search_path = public as $$
  select case
    when r = 'developer' then true                                       -- the Developer has everything
    when k in ('news.read', 'offers.use') then true                      -- what members join for
    when k in ('points.create', 'permissions.manage') then r = 'super_admin'
    when k = 'points.request_stock' and r in ('super_admin', 'member') then false
    when r = 'member' and k not in ('points.send', 'companies.use') then false  -- members never get admin features
    else null
  end;
$$;

create or replace function public._perm_lock_reason(r text, k text) returns text
language sql immutable set search_path = public as $$
  select case
    when r = 'developer' then 'The Developer always has every permission.'
    when k in ('news.read', 'offers.use') then 'Everyone can read News and use My offers.'
    when k = 'points.create' then 'Only the Developer and Super Admins create points.'
    when k = 'permissions.manage' then 'Only the Developer and Super Admins open the Permissions page.'
    when k = 'points.request_stock' and r = 'super_admin' then 'Super Admins create points instead.'
    when r = 'member' and k = 'points.request_stock' then 'Only admins hold top-up stock.'
    when r = 'member' and k not in ('points.send', 'companies.use') then 'Members never get admin features.'
    else null
  end;
$$;

-- ---------------------------------------------------------------------------
-- What an owner typed, made safe to show
-- ---------------------------------------------------------------------------
-- One line: no invisible or text-direction characters (a pasted number often brings some), single spaces, null when empty.
create or replace function public._co_line(t text) returns text
language sql immutable set search_path = public, pg_temp as $$
  select nullif(btrim(regexp_replace(regexp_replace(coalesce(t, ''),
    '[\u0001-\u0008\u000e-\u001f\u007f-\u009f\u00ad\u034f\u061c\u115f\u1160\u17b4\u17b5\u180e\u200b-\u200f\u202a-\u202e\u2060-\u206f\u3164\ufeff\uffa0\ufff9-\ufffb]', '', 'g'),
    '[\t\n\u000b\f\r \u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000]+', ' ', 'g')), '');
$$;

-- The same for a longer text, which keeps its lines (never more than one empty line in a row).
create or replace function public._co_text(t text) returns text
language sql immutable set search_path = public, pg_temp as $$
  select nullif(btrim(regexp_replace(string_agg(coalesce(public._co_line(line), ''), E'\n' order by n), '\n{3,}', E'\n\n', 'g'), E'\n'), '')
  from regexp_split_to_table(replace(coalesce(t, ''), E'\r\n', E'\n'), '[\n\r\u2028\u2029]') with ordinality as x(line, n);
$$;

-- "+65 (8123) 4567" -> "+65 8123 4567". Null when it isn't a full number with its country code.
create or replace function public._co_phone(t text) returns text
language sql immutable set search_path = public, pg_temp as $$
  select case when t ~ '^\+[0-9 ().-]+$' and regexp_replace(t, '[^0-9]', '', 'g') ~ '^[1-9][0-9]{7,14}$'
    then '+' || btrim(regexp_replace(t, '[^0-9]+', ' ', 'g')) end;
$$;

-- The company as it is saved, or the first problem in words for the owner. Anything not listed here is dropped.
create or replace function public._co_clean(c jsonb, out clean jsonb, out problem text)
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_name text; v_about text; v_area text; v_person text; v_phone text; v_whatsapp text; v_email text; v_website text;
  v_fields jsonb; v_services jsonb := '[]'::jsonb;
  s jsonb; s_name text; s_about text;
begin
  if c is null or jsonb_typeof(c) <> 'object' or octet_length(c::text) > 40000 then
    problem := 'This can''t be saved. Please check what you typed.'; return;
  end if;

  v_name := public._co_line(c ->> 'name');
  if v_name is null or char_length(v_name) not between 2 and 80 then
    problem := 'Give the company''s name (2 to 80 characters).'; return;
  end if;

  if jsonb_typeof(c -> 'fields') = 'array' then
    select jsonb_agg(f.key order by f.sort) into v_fields from public.company_fields f where c -> 'fields' ? f.key;
  end if;
  if v_fields is null or jsonb_array_length(v_fields) > 3 then
    problem := 'Choose 1 to 3 types of business.'; return;
  end if;

  v_about := public._co_text(c ->> 'about');
  if v_about is null or char_length(v_about) not between 10 and 1000 then
    problem := 'Say in a few words what the company does (10 to 1,000 characters).'; return;
  end if;

  if jsonb_typeof(c -> 'services') = 'array' then
    for s in select * from jsonb_array_elements(c -> 'services') loop
      continue when jsonb_typeof(s) <> 'object';
      s_name := public._co_line(s ->> 'name');
      s_about := public._co_line(s ->> 'about');
      continue when s_name is null and s_about is null;  -- a row left empty
      if s_name is null or char_length(s_name) not between 2 and 80 then
        problem := 'Give each service a name (2 to 80 characters).'; return;
      end if;
      if char_length(s_about) > 200 then
        problem := 'Keep the words about each service to 200 characters.'; return;
      end if;
      v_services := v_services || jsonb_build_object('name', s_name, 'about', s_about);
    end loop;
  end if;
  if jsonb_array_length(v_services) not between 1 and 10 then
    problem := 'List 1 to 10 services.'; return;
  end if;

  v_area := public._co_line(c ->> 'area');
  if char_length(v_area) > 80 then
    problem := 'Keep "Where you work" to 80 characters.'; return;
  end if;
  v_person := public._co_line(c ->> 'contact_name');
  if char_length(v_person) > 60 then
    problem := 'Keep the contact person''s name to 60 characters.'; return;
  end if;

  if public._co_line(c ->> 'phone') is not null then
    v_phone := public._co_phone(public._co_line(c ->> 'phone'));
    if v_phone is null then problem := 'Check the phone number. Start with + and the country code, like +65 8123 4567.'; return; end if;
  end if;
  if public._co_line(c ->> 'whatsapp') is not null then
    v_whatsapp := public._co_phone(public._co_line(c ->> 'whatsapp'));
    if v_whatsapp is null then problem := 'Check the WhatsApp number. Start with + and the country code, like +65 8123 4567.'; return; end if;
  end if;

  -- Plain characters only, so an address can't carry extra receivers or words into the email app.
  v_email := public._co_line(c ->> 'email');
  if v_email is not null and (char_length(v_email) > 254
     or v_email !~* '^[a-z0-9._+''-]+@([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}$') then
    problem := 'Check the email address.'; return;
  end if;

  -- Only web pages, never javascript: or the like, and no user name before the real address.
  v_website := public._co_line(c ->> 'website');
  if v_website is not null then
    if v_website !~* '^https?://' then v_website := 'https://' || v_website; end if;
    if char_length(v_website) > 200
       or v_website !~* '^https?://([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+([a-z]{2,}|xn--[a-z0-9-]+)(:[0-9]{1,5})?([/?#][^\s<>"''\\]*)?$' then
      problem := 'Check the website address, like www.example.com.'; return;
    end if;
  end if;

  if coalesce(v_phone, v_whatsapp, v_email, v_website) is null then
    problem := 'Give at least one way to contact the company: phone, WhatsApp, email or website.'; return;
  end if;

  clean := jsonb_strip_nulls(jsonb_build_object(
    'name', v_name, 'fields', v_fields, 'about', v_about, 'services', v_services, 'area', v_area,
    'contact_name', v_person, 'phone', v_phone, 'whatsapp', v_whatsapp, 'email', v_email, 'website', v_website));
end;
$$;

create or replace function public._co_log(company uuid, what text, why text default null) returns void
language sql security definer set search_path = public, pg_temp as $$
  insert into public.company_changes (company_id, by_email, action, note)
  values (company, (select email from public.profiles where id = auth.uid()), what, why);
$$;

create or replace function public._co_fields() returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('key', key, 'label', label, 'words', words) order by sort, key), '[]'::jsonb)
  from public.company_fields;
$$;

create or replace function public._co_off() returns jsonb
language sql immutable set search_path = public, pg_temp as $$
  select jsonb_build_object('ok', false, 'error', 'not_allowed', 'message', 'Member companies aren''t open to you right now.');
$$;

-- ---------------------------------------------------------------------------
-- For members
-- ---------------------------------------------------------------------------
-- Every company on view, without its contact details: those come one company at a time, from company_open().
create or replace function public.companies_list() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if not public.has_perm('companies.use') then
    return public._co_off();
  end if;
  return jsonb_build_object('ok', true, 'fields', public._co_fields(), 'companies', (
    select coalesce(jsonb_agg(
      (co.live - array['contact_name', 'phone', 'whatsapp', 'email', 'website'])
        || jsonb_build_object('id', co.id, 'mine', co.owner_id = auth.uid())
      order by lower(co.live ->> 'name'), co.id), '[]'::jsonb)
    from public.companies co join public.profiles p on p.id = co.owner_id
    where co.live is not null and not co.hidden and p.status = 'approved'));
end;
$$;

-- One company on view, with the contact details its owner chose to show.
create or replace function public.company_open(target uuid) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  found_one jsonb;
begin
  if not public.has_perm('companies.use') then
    return public._co_off();
  end if;
  select co.live || jsonb_build_object('id', co.id, 'mine', co.owner_id = auth.uid()) into found_one
  from public.companies co join public.profiles p on p.id = co.owner_id
  where co.id = target and co.live is not null and not co.hidden and p.status = 'approved';
  if not found then
    return public._pt_err('not_found', 'This company isn''t listed any more.');
  end if;
  return jsonb_build_object('ok', true, 'fields', public._co_fields(), 'company', found_one);
end;
$$;

-- The caller's own companies, on view or not.
create or replace function public.my_companies() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if not public.has_perm('companies.use') then
    return public._co_off();
  end if;
  return jsonb_build_object('ok', true, 'fields', public._co_fields(), 'limit', 5, 'companies', (
    select coalesce(jsonb_agg(jsonb_build_object('id', id, 'live', live, 'draft', draft, 'state', state, 'note', note, 'hidden', hidden)
      order by created_at, id), '[]'::jsonb)
    from public.companies where owner_id = auth.uid()));
end;
$$;

-- Adds a company (target null) or changes one of the caller's own. The whole company is sent each time.
create or replace function public.company_save(target uuid, content jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  clean jsonb;
  problem text;
  co public.companies;
  shown jsonb;
  -- What works at once: nothing in it can carry words that staff should have checked.
  quick constant text[] := array['phone', 'whatsapp', 'email'];
begin
  if not public.has_perm('companies.use') then
    return public._co_off();
  end if;
  select x.clean, x.problem into clean, problem from public._co_clean(content) x;
  if problem is not null then
    return public._pt_err('not_valid', problem);
  end if;

  -- One save at a time for each member, so two quick taps can't pass the limit or add a company twice.
  perform 1 from public.profiles where id = me for no key update;
  if exists (select 1 from public.companies where owner_id = me and id is distinct from target
             and lower(coalesce(draft, live) ->> 'name') = lower(clean ->> 'name')) then
    return public._pt_err('same_name', 'You have already listed a company with this name.');
  end if;

  if target is null then
    if (select count(*) from public.companies where owner_id = me) >= 5 then
      return public._pt_err('too_many', 'You can list up to 5 companies.');
    end if;
    insert into public.companies (owner_id, draft) values (me, clean) returning * into co;
    perform public._co_log(co.id, 'sent');
    return jsonb_build_object('ok', true, 'id', co.id, 'state', co.state);
  end if;

  select * into co from public.companies where id = target and owner_id = me for update;
  if not found then
    return public._pt_err('not_found', 'This company isn''t there any more.');
  end if;
  if (select count(*) from public.company_changes where company_id = co.id and changed_at > now() - interval '1 day') >= 60 then
    return public._pt_err('too_fast', 'That''s a lot of changes for one day. Please try again tomorrow.');
  end if;

  shown := co.live;
  if shown is not null then
    shown := (shown - quick) || (select coalesce(jsonb_object_agg(key, value), '{}'::jsonb) from jsonb_each(clean) where key = any (quick));
    -- A person's name they no longer want shown goes at once; a new one waits for the check. So does a website they remove.
    if shown -> 'contact_name' is distinct from clean -> 'contact_name' then shown := shown - 'contact_name'; end if;
    if not clean ? 'website' then shown := shown - 'website'; end if;
    if shown <> co.live then
      perform public._co_log(co.id, 'contact');
    end if;
  end if;

  if shown = clean then  -- everything in it is approved already
    update public.companies set live = shown, draft = null, state = 'approved', note = null, rev = rev + 1
    where id = co.id returning * into co;
  elsif co.state = 'waiting' and clean = co.draft then  -- the same again, for example after a lost answer
    update public.companies set live = shown where id = co.id returning * into co;
  else
    update public.companies set live = shown, draft = clean, state = 'waiting', note = null, rev = rev + 1, sent_at = now()
    where id = co.id returning * into co;
    perform public._co_log(co.id, 'sent');
  end if;
  return jsonb_build_object('ok', true, 'id', co.id, 'state', co.state);
end;
$$;

-- The owner hides their company or shows it again. Needs no check, because the approved words don't change.
create or replace function public.company_show(target uuid, show boolean) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  was boolean;
begin
  if not public.has_perm('companies.use') then
    return public._co_off();
  end if;
  select hidden into was from public.companies where id = target and owner_id = auth.uid() for update;
  if not found or show is null then
    return public._pt_err('not_found', 'This company isn''t there any more.');
  end if;
  if was = show then
    update public.companies set hidden = not show where id = target;
    perform public._co_log(target, case when show then 'shown' else 'hidden' end);
  end if;
  return jsonb_build_object('ok', true, 'hidden', not show);
end;
$$;

create or replace function public.company_delete(target uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not public.has_perm('companies.use') then
    return public._co_off();
  end if;
  delete from public.companies where id = target and owner_id = auth.uid();
  if not found then
    return public._pt_err('not_found', 'This company isn''t there any more.');
  end if;
  return jsonb_build_object('ok', true);
end;
$$;

-- ---------------------------------------------------------------------------
-- For staff. These work while the switch is off, so companies can be ready before members see them.
-- ---------------------------------------------------------------------------
create or replace function public.companies_waiting() returns integer
language sql stable security definer set search_path = public, pg_temp as $$
  select case when public.has_perm('companies.check') then
    (select count(*)::integer from public.companies co join public.profiles p on p.id = co.owner_id
     where co.state = 'waiting' and p.status = 'approved') else 0 end;
$$;

-- Every company, those waiting first (longest wait on top). The owner's own email and phone only for those who may see the Clients list.
create or replace function public.companies_to_check() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  clients boolean := public.has_perm('clients.view');
begin
  if not public.has_perm('companies.check') then
    return public._pt_err('not_admin', 'You don''t have permission to check companies.');
  end if;
  return jsonb_build_object('ok', true, 'fields', public._co_fields(), 'companies', (
    select coalesce(jsonb_agg(jsonb_build_object(
      'id', co.id, 'live', co.live, 'draft', co.draft, 'state', co.state, 'note', co.note, 'hidden', co.hidden, 'rev', co.rev,
      'sent_at', co.sent_at, 'checked_at', co.checked_at, 'checked_by', co.checked_by_email,
      'owner', jsonb_build_object('name', p.name, 'member_no', p.member_no, 'status', p.status, 'me', p.id = auth.uid(),
        'email', case when clients then p.email end, 'phone', case when clients then p.phone end),
      'history', (select coalesce(jsonb_agg(jsonb_build_object('at', h.changed_at, 'by', h.by_email, 'action', h.action, 'note', h.note) order by h.id desc), '[]'::jsonb)
                  from (select * from public.company_changes where company_id = co.id order by id desc limit 10) h))
      order by co.state <> 'waiting', case when co.state = 'waiting' then co.sent_at end, lower(coalesce(co.draft, co.live) ->> 'name'), co.id), '[]'::jsonb)
    from public.companies co join public.profiles p on p.id = co.owner_id));
end;
$$;

-- decision: approve (show the version that was sent), return (don't, and say why) or take_down (stop showing the
-- approved version, and say why). The owner reads the reason. seen_rev: the version the person had on screen.
create or replace function public.company_check(target uuid, seen_rev integer, decision text, reason text default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  co public.companies;
  why text := public._co_line(reason);
  mail text := (select email from public.profiles where id = auth.uid());
begin
  if not public.has_perm('companies.check') then
    return public._pt_err('not_admin', 'You don''t have permission to check companies.');
  end if;
  select * into co from public.companies where id = target for update;
  if not found then
    return public._pt_err('not_found', 'This company isn''t there any more.');
  end if;
  if co.rev is distinct from seen_rev then
    return public._pt_err('changed', 'This company changed while you were looking. Check the new version.');
  end if;
  if co.owner_id = auth.uid() and public.my_role() not in ('developer', 'super_admin') then
    return public._pt_err('own_company', 'Someone else on the staff must check your own company.');
  end if;

  if decision = 'approve' and co.draft is not null then
    update public.companies set live = draft, draft = null, state = 'approved', note = null,
      rev = rev + 1, checked_at = now(), checked_by_email = mail where id = co.id;
    perform public._co_log(co.id, 'approved');
    return jsonb_build_object('ok', true, 'state', 'approved');
  end if;
  if not coalesce((decision = 'return' and co.draft is not null) or (decision = 'take_down' and co.live is not null), false) then
    return public._pt_err('nothing', 'There is nothing to do for this company now.');
  end if;
  if why is null or char_length(why) not between 3 and 300 then
    return public._pt_err('bad_reason', 'Say why, so the member knows what to change (3 to 300 characters).');
  end if;
  update public.companies set
    live = case when decision = 'take_down' then null else live end,
    draft = coalesce(draft, live), state = 'returned', note = why,
    rev = rev + 1, checked_at = now(), checked_by_email = mail where id = co.id;
  perform public._co_log(co.id, case when decision = 'take_down' then 'taken_down' else 'returned' end, why);
  return jsonb_build_object('ok', true, 'state', 'returned');
end;
$$;

do $$
declare f text;
begin
  foreach f in array array[
    'public._co_line(text)', 'public._co_text(text)', 'public._co_phone(text)', 'public._co_clean(jsonb)',
    'public._co_log(uuid, text, text)', 'public._co_fields()', 'public._co_off()',
    'public._perm_lock(text, text)', 'public._perm_lock_reason(text, text)'] loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f);
  end loop;
  foreach f in array array[
    'public.companies_list()', 'public.company_open(uuid)', 'public.my_companies()', 'public.company_save(uuid, jsonb)',
    'public.company_show(uuid, boolean)', 'public.company_delete(uuid)', 'public.companies_waiting()',
    'public.companies_to_check()', 'public.company_check(uuid, integer, text, text)'] loop
    execute format('revoke all on function %s from public, anon, service_role', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- Make the Supabase API see the new functions at once.
notify pgrst, 'reload schema';

-- The check: every line must say OK. It only reads.
select 'members may hold the permission' as what,
  case when public._perm_lock('member', 'companies.use') is null then 'OK' else 'RUN 018 AGAIN' end as result
union all select 'nobody reads the tables directly', case when not has_table_privilege('authenticated', 'public.companies', 'select')
  and not has_table_privilege('anon', 'public.companies', 'select') then 'OK' else 'RUN 018 AGAIN' end
union all select 'types of business', case when count(*) >= 24 then 'OK' else 'RUN 018 AGAIN' end from public.company_fields
union all select label, case when is_on then 'OK, on' else 'OK, off' end from public.features where key = 'companies';
