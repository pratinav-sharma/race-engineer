-- Player accounts. Each player can reach only their own rows, and deleting the
-- account removes them. The size limits stop one account from filling the database.
create table public.settings (
  user_id uuid primary key default auth.uid() references auth.users on delete cascade,
  data jsonb not null check (octet_length(data::text) <= 10000)
);

create table public.debriefs (
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  session text not null check (length(session) <= 40),
  report jsonb not null check (octet_length(report::text) <= 200000),
  saved_at timestamptz not null default now(),
  primary key (user_id, session)
);
create index debriefs_latest on public.debriefs (user_id, saved_at desc);

alter table public.settings enable row level security;
alter table public.debriefs enable row level security;

-- New tables can start with every privilege, so clear them and grant only what the app uses.
revoke all on public.settings, public.debriefs from anon, authenticated;
grant select, insert, update on public.settings, public.debriefs to authenticated;

create policy "Read own settings" on public.settings for select to authenticated
  using ((select auth.uid()) = user_id);
create policy "Add own settings" on public.settings for insert to authenticated
  with check ((select auth.uid()) = user_id);
create policy "Change own settings" on public.settings for update to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

create policy "Read own debriefs" on public.debriefs for select to authenticated
  using ((select auth.uid()) = user_id);
create policy "Add own debriefs" on public.debriefs for insert to authenticated
  with check ((select auth.uid()) = user_id);
create policy "Change own debriefs" on public.debriefs for update to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

-- Deleting an account needs more rights than a player has. That part stays in a
-- schema the API can't reach, and removes only the caller.
create schema private;
revoke all on schema private from public;
grant usage on schema private to authenticated;

create function private.delete_account() returns void
language sql security definer set search_path = ''
as $$ delete from auth.users where id = (select auth.uid()) $$;
revoke execute on function private.delete_account() from public, anon;
grant execute on function private.delete_account() to authenticated;

create function public.delete_account() returns void
language sql security invoker set search_path = ''
as $$ select private.delete_account() $$;
revoke execute on function public.delete_account() from public, anon;
grant execute on function public.delete_account() to authenticated;
