create or replace function public.is_moderator()
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.mods
    where user_id = auth.uid()
  );
$$;

alter table public.mods enable row level security;
revoke all on table public.mods from anon, authenticated;

revoke all on function public.is_moderator() from public, anon;
grant execute on function public.is_moderator() to authenticated;

create table if not exists public.verified_games (
  owner_id uuid not null references auth.users(id) on delete cascade,
  game_id text not null,
  game_data jsonb not null check (jsonb_typeof(game_data) = 'object'),
  verified_at timestamptz not null default now(),
  primary key (owner_id, game_id)
);

alter table public.verified_games enable row level security;

drop policy if exists verified_games_public_read on public.verified_games;
create policy verified_games_public_read
  on public.verified_games for select
  to anon, authenticated
  using (true);

drop policy if exists verified_games_moderator_insert on public.verified_games;
create policy verified_games_moderator_insert
  on public.verified_games for insert
  to authenticated
  with check (public.is_moderator());

drop policy if exists verified_games_moderator_update on public.verified_games;
create policy verified_games_moderator_update
  on public.verified_games for update
  to authenticated
  using (public.is_moderator())
  with check (public.is_moderator());

drop policy if exists verified_games_moderator_delete on public.verified_games;
create policy verified_games_moderator_delete
  on public.verified_games for delete
  to authenticated
  using (public.is_moderator());

grant select on public.verified_games to anon, authenticated;
grant insert, update, delete on public.verified_games to authenticated;

create or replace function public.get_mod_saves()
returns table (
  user_id uuid,
  email text,
  data jsonb,
  updated_at timestamptz
)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select s.user_id, s.email, s.data, s.updated_at
  from public.saves as s
  where public.is_moderator()
  order by s.updated_at desc;
$$;

revoke all on function public.get_mod_saves() from public, anon;
grant execute on function public.get_mod_saves() to authenticated;
