create table if not exists public.meal_plans (
    id uuid primary key,
    user_id uuid not null references auth.users (id) on delete cascade,
    name text not null check (char_length(name) between 1 and 160),
    meal text not null check (meal in ('Breakfast', 'Lunch', 'Dinner', 'Snack')),
    serving text not null default '',
    calories integer not null default 0 check (calories >= 0),
    protein double precision not null default 0 check (protein >= 0),
    carbohydrates double precision not null default 0 check (carbohydrates >= 0),
    fat double precision not null default 0 check (fat >= 0),
    planned_for timestamptz not null,
    notes text not null default '' check (char_length(notes) <= 2000)
);

create index if not exists meal_plans_user_date_idx
    on public.meal_plans (user_id, planned_for);

alter table public.meal_plans enable row level security;

grant select, insert, update, delete on public.meal_plans to authenticated;

drop policy if exists "Users can view their own meal plans" on public.meal_plans;
create policy "Users can view their own meal plans"
    on public.meal_plans for select
    to authenticated
    using ((select auth.uid()) = user_id);

drop policy if exists "Users can create their own meal plans" on public.meal_plans;
create policy "Users can create their own meal plans"
    on public.meal_plans for insert
    to authenticated
    with check ((select auth.uid()) = user_id);

drop policy if exists "Users can update their own meal plans" on public.meal_plans;
create policy "Users can update their own meal plans"
    on public.meal_plans for update
    to authenticated
    using ((select auth.uid()) = user_id)
    with check ((select auth.uid()) = user_id);

drop policy if exists "Users can delete their own meal plans" on public.meal_plans;
create policy "Users can delete their own meal plans"
    on public.meal_plans for delete
    to authenticated
    using ((select auth.uid()) = user_id);

create table if not exists public.ai_plan_usage (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references auth.users (id) on delete cascade,
    created_at timestamptz not null default now()
);

create index if not exists ai_plan_usage_user_date_idx
    on public.ai_plan_usage (user_id, created_at desc);

alter table public.ai_plan_usage enable row level security;
revoke all on public.ai_plan_usage from anon, authenticated;

create or replace function public.claim_weekly_ai_plan(p_user_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
    recent_count integer;
begin
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_user_id::text, 0));
    select count(*) into recent_count
    from public.ai_plan_usage
    where user_id = p_user_id
      and created_at >= pg_catalog.now() - interval '7 days';

    if recent_count >= 5 then
        return false;
    end if;

    insert into public.ai_plan_usage (user_id) values (p_user_id);
    return true;
end;
$$;

revoke all on function public.claim_weekly_ai_plan(uuid) from public, anon, authenticated;
grant execute on function public.claim_weekly_ai_plan(uuid) to service_role;
