-- Ozmetra Compliance: requests from the ISO 9001 page for SMEs (ozmetra.com/iso-9001/).
--
-- Opens source = 'iso9001' and page = 'iso9001'. Nothing else changes.
-- Built on the functions as they were live on 2026-12-03 (join_waitlist already had p_plan,
-- added in a migration applied to the project but not kept in this folder).
-- On rows with source = 'iso9001':
--   quiz_size    is the company size (s: under 10, m: 10 to 100, l: over 100)
--   first_prompt is "Motivo: <why they need the ISO>" plus their optional note
--   role         is 'other'

alter table public.waitlist drop constraint waitlist_source_check;
alter table public.waitlist add constraint waitlist_source_check check (source in ('hero','waitlist','blog','startups','iso9001'));

alter table public.waitlist drop constraint waitlist_page_check;
alter table public.waitlist add constraint waitlist_page_check check (page in ('home','startups','recursos','iso9001'));

alter table public.call_requests drop constraint call_requests_page_check;
alter table public.call_requests add constraint call_requests_page_check check (page in ('home','startups','recursos','iso9001'));

-- join_waitlist: same signature and body as live, with 'iso9001' accepted as page
create or replace function public.join_waitlist(
  p_email text, p_company text, p_role text, p_lang text,
  p_quiz_phase text, p_quiz_size text, p_quiz_pain text,
  p_source text, p_consent boolean, p_article text default null,
  p_prompt text default null, p_page text default null,
  p_utm_source text default null, p_utm_medium text default null, p_utm_campaign text default null,
  p_plan text default null
) returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_email text := lower(trim(p_email));
  v_article text := nullif(lower(trim(coalesce(p_article, ''))), '');
  v_prompt text := nullif(left(trim(coalesce(p_prompt, '')), 500), '');
  v_page text := nullif(p_page, '');
  v_plan text := nullif(p_plan, '');
begin
  if p_consent is not true then
    raise exception 'consent_required' using errcode = '22023';
  end if;
  if v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]{2,}$' or char_length(v_email) > 254 then
    raise exception 'invalid_email' using errcode = '22023';
  end if;
  if v_article is not null and v_article !~ '^[a-z0-9-]{1,120}$' then
    v_article := null;
  end if;
  if v_page is not null and v_page not in ('home','startups','recursos','iso9001') then
    v_page := null;
  end if;
  if v_plan is not null and v_plan not in ('free','custom','programs') then
    v_plan := null;
  end if;

  insert into public.waitlist (email, company, role, lang, quiz_phase, quiz_size, quiz_pain, source, article, first_prompt,
                               page, utm_source, utm_medium, utm_campaign, plan, consent)
  values (
    v_email,
    nullif(left(trim(coalesce(p_company, '')), 160), ''),
    nullif(p_role, ''),
    coalesce(nullif(p_lang, ''), 'es'),
    nullif(p_quiz_phase, ''),
    nullif(p_quiz_size, ''),
    nullif(p_quiz_pain, ''),
    coalesce(nullif(p_source, ''), 'waitlist'),
    v_article,
    v_prompt,
    v_page,
    nullif(left(trim(coalesce(p_utm_source, '')), 120), ''),
    nullif(left(trim(coalesce(p_utm_medium, '')), 120), ''),
    nullif(left(trim(coalesce(p_utm_campaign, '')), 120), ''),
    v_plan,
    true
  )
  on conflict (lower(email)) do update set
    company      = coalesce(excluded.company, public.waitlist.company),
    role         = coalesce(excluded.role, public.waitlist.role),
    quiz_phase   = coalesce(excluded.quiz_phase, public.waitlist.quiz_phase),
    quiz_size    = coalesce(excluded.quiz_size, public.waitlist.quiz_size),
    quiz_pain    = coalesce(excluded.quiz_pain, public.waitlist.quiz_pain),
    article      = coalesce(public.waitlist.article, excluded.article),
    first_prompt = coalesce(excluded.first_prompt, public.waitlist.first_prompt),
    page         = coalesce(public.waitlist.page, excluded.page),
    utm_source   = coalesce(public.waitlist.utm_source, excluded.utm_source),
    utm_medium   = coalesce(public.waitlist.utm_medium, excluded.utm_medium),
    utm_campaign = coalesce(public.waitlist.utm_campaign, excluded.utm_campaign),
    plan         = coalesce(excluded.plan, public.waitlist.plan),
    consent_at   = now();
end;
$$;

-- request_call: same signature and body as live, with 'iso9001' accepted as page
create or replace function public.request_call(
  p_name text, p_phone_prefix text, p_phone text, p_slot text, p_lang text, p_consent boolean,
  p_page text default null, p_utm_source text default null, p_utm_medium text default null, p_utm_campaign text default null
) returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_phone text := regexp_replace(coalesce(p_phone, ''), '[\s\-().]', '', 'g');
  v_page text := nullif(p_page, '');
begin
  if p_consent is not true then
    raise exception 'consent_required' using errcode = '22023';
  end if;
  if char_length(trim(coalesce(p_name, ''))) = 0 then
    raise exception 'invalid_name' using errcode = '22023';
  end if;
  if v_phone !~ '^[0-9]{6,15}$' then
    raise exception 'invalid_phone' using errcode = '22023';
  end if;
  if v_page is not null and v_page not in ('home','startups','recursos','iso9001') then
    v_page := null;
  end if;

  insert into public.call_requests (name, phone_prefix, phone, slot, lang, consent, page, utm_source, utm_medium, utm_campaign)
  values (left(trim(p_name), 120), p_phone_prefix, v_phone, p_slot, coalesce(nullif(p_lang, ''), 'es'), true, v_page,
          nullif(left(trim(coalesce(p_utm_source, '')), 120), ''),
          nullif(left(trim(coalesce(p_utm_medium, '')), 120), ''),
          nullif(left(trim(coalesce(p_utm_campaign, '')), 120), ''));
end;
$$;
