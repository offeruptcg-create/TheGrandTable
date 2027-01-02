alter table public.verified_games
  add column if not exists name text,
  add column if not exists cover text,
  add column if not exists owner_name text,
  add column if not exists plays integer not null default 0,
  add column if not exists version bigint not null default 1;

update public.verified_games
   set name = coalesce(name, game_data->>'name', game_data->>'title', 'Untitled game'),
       cover = coalesce(cover, game_data->>'banner', game_data->>'cover', game_data->>'back'),
       owner_name = coalesce(owner_name, 'a creator')
 where name is null or cover is null or owner_name is null;

create unique index if not exists verified_games_game_id_uidx
  on public.verified_games (game_id);

create table if not exists public.game_submissions (
  owner_id uuid not null references auth.users(id) on delete cascade,
  game_id text not null,
  name text not null,
  cover text,
  owner_name text not null,
  game_data jsonb not null check (jsonb_typeof(game_data) = 'object'),
  status text not null default 'pending'
    check (status in ('pending', 'approved', 'rejected')),
  note text,
  submitted_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (owner_id, game_id)
);

create unique index if not exists game_submissions_game_id_uidx
  on public.game_submissions (game_id);

alter table public.game_submissions enable row level security;
revoke all on table public.game_submissions from public, anon, authenticated;
revoke insert, update, delete on table public.verified_games from anon, authenticated;

create or replace function public.list_games()
returns table (
  id text,
  name text,
  cover text,
  owner uuid,
  owner_name text,
  plays integer,
  version bigint
)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select v.game_id, v.name, v.cover, v.owner_id, v.owner_name, v.plays, v.version
    from public.verified_games as v
   order by v.verified_at desc;
$$;

create or replace function public.get_game(gid text)
returns jsonb
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select jsonb_build_object(
    'id', v.game_id,
    'name', v.name,
    'data', v.game_data,
    'owner', v.owner_id,
    'owner_name', v.owner_name,
    'version', v.version,
    'plays', v.plays
  )
    from public.verified_games as v
   where v.game_id = $1;
$$;

create or replace function public.submit_game(
  gid text,
  gname text,
  gcover text,
  who text,
  gdata jsonb
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if auth.uid() is null then
    raise exception 'Sign in before submitting a game';
  end if;
  if nullif(btrim(gid), '') is null or nullif(btrim(gname), '') is null
     or gdata is null or jsonb_typeof(gdata) <> 'object' then
    raise exception 'A game ID, name, and game data are required';
  end if;
  if exists (
    select 1 from public.verified_games as v
     where v.game_id = btrim(gid) and v.owner_id <> auth.uid()
  ) or exists (
    select 1 from public.game_submissions as s
     where s.game_id = btrim(gid) and s.owner_id <> auth.uid()
  ) then
    raise exception 'That game ID is already in use';
  end if;

  insert into public.game_submissions (
    owner_id, game_id, name, cover, owner_name, game_data, status, note,
    submitted_at, updated_at
  )
  values (
    auth.uid(), btrim(gid), left(btrim(gname), 120), gcover,
    left(coalesce(nullif(btrim(who), ''), 'Creator'), 40), gdata,
    'pending', null, now(), now()
  )
  on conflict (owner_id, game_id) do update
    set name = excluded.name,
        cover = excluded.cover,
        owner_name = excluded.owner_name,
        game_data = excluded.game_data,
        status = 'pending',
        note = null,
        submitted_at = now(),
        updated_at = now();
end;
$$;

create or replace function public.my_game_status()
returns table (
  id text,
  live boolean,
  status text,
  note text
)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select s.game_id,
         v.game_id is not null,
         s.status,
         s.note
    from public.game_submissions as s
    left join public.verified_games as v
      on v.owner_id = s.owner_id and v.game_id = s.game_id
   where s.owner_id = auth.uid();
$$;

create or replace function public.review_queue()
returns table (
  id text,
  name text,
  cover text,
  owner_name text,
  is_update boolean,
  submitted_at timestamptz
)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select s.game_id, s.name, s.cover, s.owner_name,
         v.game_id is not null, s.submitted_at
    from public.game_submissions as s
    left join public.verified_games as v
      on v.owner_id = s.owner_id and v.game_id = s.game_id
   where s.status = 'pending'
     and public.is_moderator()
   order by s.submitted_at;
$$;

create or replace function public.review_get(gid text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  result jsonb;
begin
  if not public.is_moderator() then
    raise exception 'Moderator access required';
  end if;

  select jsonb_build_object(
    'id', s.game_id,
    'name', s.name,
    'data', s.game_data,
    'owner', s.owner_id,
    'owner_name', s.owner_name,
    'submitted_at', s.submitted_at
  )
    into result
    from public.game_submissions as s
   where s.game_id = $1 and s.status = 'pending';

  return result;
end;
$$;

create or replace function public.review_game(
  gid text,
  stamp timestamptz,
  ok boolean,
  why text
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  submission public.game_submissions%rowtype;
begin
  if not public.is_moderator() then
    raise exception 'Moderator access required';
  end if;

  select s.*
    into submission
    from public.game_submissions as s
   where s.game_id = $1 and s.status = 'pending'
   order by s.submitted_at desc
   limit 1
   for update;

  if not found or $2 is null or submission.submitted_at <> $2 then
    raise exception 'This game submission changed. Refresh the review queue.';
  end if;

  if $3 then
    insert into public.verified_games (
      owner_id, game_id, game_data, verified_at, name, cover, owner_name, plays, version
    )
    values (
      submission.owner_id, submission.game_id, submission.game_data, now(),
      submission.name, submission.cover, submission.owner_name, 0, 1
    )
    on conflict (owner_id, game_id) do update
      set game_data = excluded.game_data,
          verified_at = now(),
          name = excluded.name,
          cover = excluded.cover,
          owner_name = excluded.owner_name,
          version = public.verified_games.version + 1;

    update public.game_submissions
       set status = 'approved', note = null, updated_at = now()
     where owner_id = submission.owner_id and game_id = submission.game_id;
  else
    update public.game_submissions
       set status = 'rejected',
           note = left(nullif(btrim($4), ''), 300),
           updated_at = now()
     where owner_id = submission.owner_id and game_id = submission.game_id;
  end if;
end;
$$;

create or replace function public.remove_game(gid text)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  game_owner uuid;
begin
  select v.owner_id
    into game_owner
    from public.verified_games as v
   where v.game_id = $1
   limit 1;

  if game_owner is null then
    select s.owner_id
      into game_owner
      from public.game_submissions as s
     where s.game_id = $1
     limit 1;
  end if;

  if game_owner is null then
    raise exception 'Game not found';
  end if;
  if auth.uid() is distinct from game_owner and not public.is_moderator() then
    raise exception 'You cannot remove this game';
  end if;

  delete from public.verified_games as v where v.game_id = $1;
  if auth.uid() = game_owner then
    delete from public.game_submissions as s where s.game_id = $1;
  else
    update public.game_submissions as s
       set status = 'rejected', note = 'Removed by a moderator', updated_at = now()
     where s.game_id = $1;
  end if;
end;
$$;

revoke all on function public.list_games() from public, anon, authenticated;
revoke all on function public.get_game(text) from public, anon, authenticated;
revoke all on function public.submit_game(text, text, text, text, jsonb) from public, anon, authenticated;
revoke all on function public.my_game_status() from public, anon, authenticated;
revoke all on function public.review_queue() from public, anon, authenticated;
revoke all on function public.review_get(text) from public, anon, authenticated;
revoke all on function public.review_game(text, timestamptz, boolean, text) from public, anon, authenticated;
revoke all on function public.remove_game(text) from public, anon, authenticated;

grant execute on function public.list_games() to anon, authenticated;
grant execute on function public.get_game(text) to anon, authenticated;
grant execute on function public.submit_game(text, text, text, text, jsonb) to authenticated;
grant execute on function public.my_game_status() to authenticated;
grant execute on function public.review_queue() to authenticated;
grant execute on function public.review_get(text) to authenticated;
grant execute on function public.review_game(text, timestamptz, boolean, text) to authenticated;
grant execute on function public.remove_game(text) to authenticated;
