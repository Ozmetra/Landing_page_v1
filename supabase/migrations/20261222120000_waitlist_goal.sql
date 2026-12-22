-- What the company wants to achieve, asked in the home form (kept in quiz_pain, which already
-- reaches the CRM as "preocupacion"): round (funding round), iso (ISO standard), order (processes).
alter table public.waitlist drop constraint waitlist_quiz_pain_check;
alter table public.waitlist add constraint waitlist_quiz_pain_check
  check (quiz_pain in ('coord','sales','hiring','report','select','follow','impact','time','round','iso','order'));
comment on column public.waitlist.quiz_pain is 'Goal on page = home since 2026-12-22: round (funding round), iso (ISO standard), order (put processes in order). Other values: main concern in the old quiz.';
