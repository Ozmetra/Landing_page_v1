-- Plan CRM (2026-12-10): CRM a medida para startups y pymes, desde 9,99 €/mes.
-- - waitlist.plan y accounts.plan admiten 'crm'.
-- - join_waitlist, request_plan, crm_set_account_plan y el alta de cuentas aceptan 'crm'.
-- - Los leads con plan 'crm' entran en el CRM con el producto 'crm-pymes' y el segmento 'pyme'.
-- - Como 'custom' y 'programs', el plan CRM queda "requested" hasta que el equipo lo activa.

alter table public.waitlist drop constraint if exists waitlist_plan_check;
alter table public.waitlist add constraint waitlist_plan_check check (plan in ('free','custom','crm','programs'));
comment on column public.waitlist.plan is 'Plan chosen on the home page: free (legacy, 0 €), custom (companies, 27,99 €/month), crm (CRM for startups and SMEs, from 9,99 €/month), programs (incubators and accelerators, from 49,99 €/month)';

alter table public.accounts drop constraint if exists accounts_plan_check;
alter table public.accounts add constraint accounts_plan_check check (plan in ('free','custom','crm','programs'));

-- Sign-up form on the home page
create or replace function public.join_waitlist(p_email text, p_company text, p_role text, p_lang text, p_quiz_phase text, p_quiz_size text, p_quiz_pain text, p_source text, p_consent boolean, p_article text default null::text, p_prompt text default null::text, p_page text default null::text, p_utm_source text default null::text, p_utm_medium text default null::text, p_utm_campaign text default null::text, p_plan text default null::text)
 returns void
 language plpgsql
 security definer
 set search_path to ''
as $function$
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
  if v_plan is not null and v_plan not in ('free','custom','crm','programs') then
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
$function$;

-- Waitlist row → CRM lead (plan crm → product crm-pymes)
create or replace function crm_private.waitlist_to_lead()
 returns trigger
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare v_segment text; v_startups boolean; v_product text;
begin
  v_startups := new.source = 'startups' or new.page = 'startups';
  v_segment := case
    when new.plan in ('free','custom','crm') then 'pyme'
    else case new.quiz_phase
      when 'accel' then 'aceleradora' when 'incub' then 'incubadora'
      when 'uni' then 'universidad' when 'corp' then 'corporate'
      when 'preseed' then 'startup' when 'seed' then 'startup' when 'seriea' then 'startup'
      else case when v_startups then 'startup' else 'otro' end end
  end;
  v_product := case
    when new.plan = 'programs' then 'programas'
    when new.plan = 'crm' then 'crm-pymes'
    when new.plan in ('free','custom') or v_startups or v_segment = 'startup' then 'diagnostico'
    else 'programas'
  end;
  perform crm_private.upsert_web_lead(
    new.email, null, null, new.company, new.role, v_segment, v_product,
    case when new.source = 'blog' then 'resource' else 'pilot' end,
    new.first_prompt,
    jsonb_strip_nulls(jsonb_build_object('origen', new.source, 'pagina', new.page, 'idioma', new.lang, 'plan', new.plan,
      'tipo_programa', new.quiz_phase, 'tamano', new.quiz_size, 'preocupacion', new.quiz_pain, 'articulo', new.article)),
    new.marketing_consent, new.utm_source, new.utm_medium, new.utm_campaign);
  return new;
exception when others then
  raise warning 'crm waitlist_to_lead: %', sqlerrm;
  return new;
end $function$;

-- New customer account from /cuenta/
create or replace function crm_private.handle_new_customer()
 returns trigger
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  m jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  v_plan text := case when m->>'plan' in ('free','custom','crm','programs') then m->>'plan' else 'free' end;
  v_program text := case when v_plan = 'programs' and m->>'program_type' in ('incub','accel','uni','corp') then m->>'program_type' end;
  v_role text := case when m->>'role' in ('founder','director','analyst','mentor','other') then m->>'role' end;
  v_lang text := case when m->>'lang' in ('es','en','fr','de','it') then m->>'lang' else 'es' end;
  v_name text := nullif(left(trim(coalesce(m->>'full_name', '')), 120), '');
  v_company text := nullif(left(trim(coalesce(m->>'company', '')), 160), '');
  v_segment text;
begin
  if m->>'account_type' is distinct from 'customer' then
    return new;
  end if;

  insert into public.accounts (id, email, full_name, company, role, program_type, plan, plan_status, plan_requested_at, lang)
  values (new.id, new.email, v_name, v_company, v_role, v_program, v_plan,
          case when v_plan = 'free' then 'active' else 'requested' end,
          case when v_plan = 'free' then null else now() end,
          v_lang)
  on conflict (id) do nothing;

  begin
    v_segment := case
      when v_plan <> 'programs' then 'pyme'
      when v_program = 'accel' then 'aceleradora'
      when v_program = 'incub' then 'incubadora'
      when v_program = 'uni' then 'universidad'
      when v_program = 'corp' then 'corporate'
      else 'otro' end;
    perform crm_private.upsert_web_lead(
      new.email, v_name, null, v_company, v_role, v_segment,
      case when v_plan = 'programs' then 'programas' when v_plan = 'crm' then 'crm-pymes' else 'diagnostico' end,
      'signup',
      'Cuenta creada en ozmetra.com con el plan ' || v_plan,
      jsonb_strip_nulls(jsonb_build_object('origen', 'cuenta', 'plan', v_plan, 'tipo_programa', v_program,
        'idioma', v_lang, 'cuenta_id', new.id)),
      true,
      nullif(left(m->>'utm_source', 120), ''), nullif(left(m->>'utm_medium', 120), ''), nullif(left(m->>'utm_campaign', 120), ''));
  exception when others then
    raise warning 'crm handle_new_customer: %', sqlerrm;
  end;
  return new;
end $function$;

-- Change of plan from the customer's profile
create or replace function public.request_plan(p_plan text)
 returns public.accounts
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  a public.accounts;
  v_old text;
  v_old_status text;
begin
  if p_plan not in ('free','custom','crm','programs') then
    raise exception 'invalid_plan' using errcode = '22023';
  end if;
  select plan, plan_status into v_old, v_old_status from public.accounts where id = (select auth.uid());
  if not found then
    raise exception 'no_account' using errcode = '42501';
  end if;

  update public.accounts set
    plan = p_plan,
    plan_status = case when p_plan = 'free' then 'active' else 'requested' end,
    plan_requested_at = case when p_plan = 'free' then null else now() end,
    cancelled_at = null,
    cancel_reason = null
  where id = (select auth.uid())
  returning * into a;

  begin
    perform crm_private.upsert_web_lead(
      a.email, a.full_name, a.phone, a.company, a.role,
      case when p_plan <> 'programs' then 'pyme'
           when a.program_type = 'accel' then 'aceleradora' when a.program_type = 'incub' then 'incubadora'
           when a.program_type = 'uni' then 'universidad' when a.program_type = 'corp' then 'corporate'
           else 'otro' end,
      case when p_plan = 'programs' then 'programas' when p_plan = 'crm' then 'crm-pymes' else 'diagnostico' end,
      'signup',
      'Cambio de plan desde su cuenta: ' || p_plan,
      jsonb_build_object('origen', 'cuenta', 'plan', p_plan, 'cuenta_id', a.id),
      true, null, null, null);
  exception when others then
    raise warning 'crm request_plan: %', sqlerrm;
  end;

  perform crm_private.account_task(a.email,
    case when v_old_status = 'cancelled' and v_old = p_plan then 'Reactivar plan ' || p_plan
         else 'Cambio de plan: ' || v_old || ' → ' || p_plan end
      || ' · ' || coalesce(a.company, a.email),
    'El cliente ' || a.email || ' ha pedido desde su perfil pasar del plan ' || v_old || ' (' || v_old_status
      || ') al plan ' || p_plan || '.'
      || case when p_plan = 'free' then ' El plan Gratis ya está activo: dejar de facturar el plan anterior.'
              else ' Llamar al cliente, activar el plan en CRM → Clientes y emitir la factura.' end);
  return a;
end $function$;

-- Plan changes made by the team from the CRM
create or replace function public.crm_set_account_plan(p_account uuid, p_plan text, p_status text)
 returns public.accounts
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare a public.accounts;
begin
  if not (select crm_private.is_member()) then
    raise exception 'Solo el equipo del CRM puede cambiar planes' using errcode = '42501';
  end if;
  if p_plan not in ('free','custom','crm','programs') or p_status not in ('active','requested','cancelled') then
    raise exception 'Plan o estado no válido' using errcode = '22023';
  end if;
  update public.accounts set
    plan = p_plan,
    plan_status = p_status,
    plan_requested_at = case when p_status = 'requested' then coalesce(plan_requested_at, now()) else plan_requested_at end,
    cancelled_at = case when p_status = 'cancelled' then coalesce(cancelled_at, now()) else null end
  where id = p_account
  returning * into a;
  if not found then
    raise exception 'Cuenta no encontrada' using errcode = 'P0002';
  end if;
  return a;
end $function$;
