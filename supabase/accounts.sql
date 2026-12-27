-- Run once in the Supabase SQL editor. Each player can reach only their own rows,
-- and deleting the account removes them.
create table public.settings (
  user_id uuid primary key default auth.uid() references auth.users on delete cascade,
  data jsonb not null
);

create table public.debriefs (
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  session text not null,
  report jsonb not null,
  saved_at timestamptz not null default now(),
  primary key (user_id, session)
);

alter table public.settings enable row level security;
alter table public.debriefs enable row level security;

create policy "Own settings" on public.settings to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy "Own debriefs" on public.debriefs to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

revoke all on public.settings, public.debriefs from anon;
grant select, insert, update, delete on public.settings, public.debriefs to authenticated;

-- Lets a signed-in player delete their own account and nothing else.
create function public.delete_account() returns void
language sql security definer set search_path = ''
as $$ delete from auth.users where id = auth.uid() $$;

revoke execute on function public.delete_account() from public, anon;
grant execute on function public.delete_account() to authenticated;
