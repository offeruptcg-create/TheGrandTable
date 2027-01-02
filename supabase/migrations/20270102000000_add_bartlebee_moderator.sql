do $$
declare
  moderator_id uuid;
begin
  select id
    into moderator_id
    from auth.users
   where lower(email) = lower('offeruptcg@gmail.com');

  if moderator_id is null then
    raise exception 'No Supabase auth user found for the requested moderator account';
  end if;

  insert into public.mods (user_id)
  select moderator_id
   where not exists (
     select 1
       from public.mods
      where user_id = moderator_id
   );
end
$$;
