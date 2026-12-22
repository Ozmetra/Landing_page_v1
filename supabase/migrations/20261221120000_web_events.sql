-- Applied to Supabase project Landing_page_v1 (oobfyooytxscmqkrwemj) on 2026-12-21.
--
-- Cookieless funnel for ozmetra.com: visits per channel, clicks on the main button, forms
-- started and valid requests. No IP, no user agent and no identifier that survives the page:
-- "view" is a random id created on every page load, used only to avoid counting twice.
-- Also opens page = 'programas' (the programmes page that used to be the home).

create table public.web_events (
  id bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  event text not null check (event in ('view','cta','form_start','form_ok','call_ok')),
  page text not null check (page in ('home','programas','startups','recursos','iso9001')),
  view uuid not null,
  entry boolean not null default false,
  lang text not null default 'es' check (lang in ('es','en','fr','de','it')),
  article text check (article ~ '^[a-z0-9-]{1,120}$'),
  referrer text check (char_length(referrer) <= 120),
  utm_source text check (char_length(utm_source) <= 120),
  utm_medium text check (char_length(utm_medium) <= 120),
  utm_campaign text check (char_length(utm_campaign) <= 120),
  unique (view, event)
);
create index web_events_created_at_idx on public.web_events (created_at);
alter table public.web_events enable row level security;
revoke all on public.web_events from anon, authenticated;
comment on table public.web_events is 'Anonymous funnel events from ozmetra.com (diseno-landing/medir.js). Written only through log_event; rows are deleted after 13 months.';
comment on column public.web_events.entry is 'First page of the visit (one per browser tab): count these as visits.';

create function public.log_event(
  p_event text, p_page text, p_view uuid, p_entry boolean default false, p_lang text default 'es',
  p_article text default null, p_referrer text default null,
  p_utm_source text default null, p_utm_medium text default null, p_utm_campaign text default null
) returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_article text := nullif(lower(trim(coalesce(p_article, ''))), '');
begin
  -- Anything unexpected is ignored: statistics must never break the page
  if p_view is null
     or p_event is null or p_event not in ('view','cta','form_start','form_ok','call_ok')
     or p_page is null or p_page not in ('home','programas','startups','recursos','iso9001') then
    return;
  end if;
  -- Flood guard: the endpoint is public
  if (select count(*) from public.web_events where created_at > now() - interval '1 minute') >= 600 then
    return;
  end if;
  if v_article !~ '^[a-z0-9-]{1,120}$' then v_article := null; end if;

  insert into public.web_events (event, page, view, entry, lang, article, referrer, utm_source, utm_medium, utm_campaign)
  values (p_event, p_page, p_view, coalesce(p_entry, false) and p_event = 'view',
          case when p_lang in ('es','en','fr','de','it') then p_lang else 'es' end,
          v_article,
          nullif(lower(left(trim(coalesce(p_referrer, '')), 120)), ''),
          nullif(lower(left(trim(coalesce(p_utm_source, '')), 120)), ''),
          nullif(lower(left(trim(coalesce(p_utm_medium, '')), 120)), ''),
          nullif(lower(left(trim(coalesce(p_utm_campaign, '')), 120)), ''))
  on conflict (view, event) do nothing;

  -- Retention: 13 months, cleaned up now and then
  if random() < 0.01 then
    delete from public.web_events where created_at < now() - interval '13 months';
  end if;
end;
$$;
revoke all on function public.log_event(text, text, uuid, boolean, text, text, text, text, text, text) from public;
grant execute on function public.log_event(text, text, uuid, boolean, text, text, text, text, text, text) to anon, authenticated;

-- Funnel per channel and page. Each step is its own column: never add them up.
create function public.web_funnel(p_from timestamptz, p_to timestamptz default now())
returns table (canal text, campana text, pagina text, visitas bigint, paginas_vistas bigint,
               clics_boton bigint, formularios_empezados bigint, solicitudes bigint, llamadas bigint)
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(utm_source, referrer, 'directo'), utm_campaign, page,
         count(*) filter (where event = 'view' and entry),
         count(*) filter (where event = 'view'),
         count(*) filter (where event = 'cta'),
         count(*) filter (where event = 'form_start'),
         count(*) filter (where event = 'form_ok'),
         count(*) filter (where event = 'call_ok')
  from public.web_events
  where created_at >= p_from and created_at < p_to
  group by 1, 2, 3
  order by 4 desc, 5 desc;
$$;
revoke all on function public.web_funnel(timestamptz, timestamptz) from public, anon, authenticated;
grant execute on function public.web_funnel(timestamptz, timestamptz) to service_role;

-- New page name in the two request tables
alter table public.waitlist drop constraint waitlist_page_check;
alter table public.waitlist add constraint waitlist_page_check check (page in ('home','programas','startups','recursos','iso9001'));
alter table public.call_requests drop constraint call_requests_page_check;
alter table public.call_requests add constraint call_requests_page_check check (page in ('home','programas','startups','recursos','iso9001'));
comment on column public.waitlist.quiz_size is 'Team size on page = home (since 2026-12-21) and source = startups (s: under 15, m: 15-60, l: over 60). Startups per intake on programme rows from 2026-10-25 (s: up to 10, m: 11-30, l: 30+)';

-- The rest of both functions stays exactly as it was: only the list of pages changes
do $do$
declare f regprocedure; d text; n text;
begin
  for f in select oid from pg_proc where pronamespace = 'public'::regnamespace and proname in ('join_waitlist','request_call') loop
    d := pg_get_functiondef(f);
    n := replace(d, $q$('home','startups','recursos','iso9001')$q$, $q$('home','programas','startups','recursos','iso9001')$q$);
    if n = d then raise exception 'page list not found in %', f; end if;
    execute n;
  end loop;
end
$do$;

-- Calls from the home are now from companies; programmes have their own page
create or replace function crm_private.call_request_to_lead()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
declare v_segment text; v_product text;
begin
  v_segment := case new.page when 'startups' then 'startup' when 'home' then 'pyme' else 'otro' end;
  v_product := case when new.page in ('startups','home') then 'diagnostico' else 'programas' end;
  perform crm_private.upsert_web_lead(
    null, new.name, new.phone_prefix || ' ' || new.phone, null, null,
    v_segment, v_product, 'call',
    'Pide llamada por la ' || case new.slot when 'am' then 'mañana' else 'tarde' end,
    jsonb_strip_nulls(jsonb_build_object('franja', new.slot, 'pagina', new.page, 'idioma', new.lang)),
    false, new.utm_source, new.utm_medium, new.utm_campaign);
  return new;
exception when others then
  raise warning 'crm call_request_to_lead: %', sqlerrm;
  return new;
end $function$;
