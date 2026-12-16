-- Erdogan's Kuran Project: accounts, groups and bookmarks (Google sign-in)
-- Run once in the Supabase SQL Editor. Safe to run again.
--
-- Who can see what
--   * Your bookmarks, last-read place and settings belong to your account and follow you to
--     every device you sign in on. Nobody else can read your settings or private bookmarks.
--   * You can share any bookmark with one or more of your groups. Only members of those groups
--     see it, in your colour and with your name, and only you can change or remove it.
--   * People join a group with its invite link and must be signed in. The group's owner can
--     remove members, make a new link (the old one stops working) or delete the group.
--   * Everything is enforced here in the database (row level security), not just in the app.

-- ---------- tables ----------
create table if not exists public.kp_profiles (           -- display name, visible to your group-mates
  user_id    uuid primary key references auth.users(id) on delete cascade,
  name       text not null default '' check (char_length(name) <= 40),
  updated_at timestamptz not null default now()
);
create table if not exists public.kp_private (            -- settings and last-read place, only you
  user_id    uuid primary key references auth.users(id) on delete cascade,
  data       jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);
create table if not exists public.kp_groups (
  id         uuid primary key default gen_random_uuid(),
  name       text not null check (char_length(name) between 1 and 40),
  owner      uuid not null references auth.users(id) on delete cascade,
  invite     text not null unique default replace(gen_random_uuid()::text, '-', ''),
  created_at timestamptz not null default now()
);
create table if not exists public.kp_members (
  group_id   uuid not null references public.kp_groups(id) on delete cascade,
  user_id    uuid not null references auth.users(id) on delete cascade,
  joined_at  timestamptz not null default now(),
  primary key (group_id, user_id)
);
create table if not exists public.kp_bookmarks (
  id          text primary key check (id ~ '^[0-9a-f]{16}$'),
  user_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  s           smallint not null check (s between 1 and 114),
  a           smallint not null check (a between 1 and 286),
  shared_with uuid[] not null default '{}',            -- groups that can see it; empty = only you
  deleted     boolean not null default false,          -- removals are kept so every device hears about them
  t           bigint not null,                         -- time of the last change (ms), set by the app
  created_at  timestamptz not null default now()
);
create index if not exists kp_bookmarks_user   on public.kp_bookmarks (user_id);
create index if not exists kp_bookmarks_shared on public.kp_bookmarks using gin (shared_with);
create index if not exists kp_members_user     on public.kp_members (user_id);

-- ---------- helpers (run with owner rights so the rules below don't loop into each other) ----------
create or replace function public.kp_my_groups() returns uuid[]
language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(group_id), '{}') from kp_members where user_id = auth.uid()
$$;
create or replace function public.kp_is_member(g uuid, u uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from kp_members where group_id = g and user_id = u)
$$;
create or replace function public.kp_shares_group(u uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from kp_members a join kp_members b on a.group_id = b.group_id
                 where a.user_id = auth.uid() and b.user_id = u)
$$;

-- ---------- row level security ----------
alter table public.kp_profiles  enable row level security;
alter table public.kp_private   enable row level security;
alter table public.kp_groups    enable row level security;
alter table public.kp_members   enable row level security;
alter table public.kp_bookmarks enable row level security;

drop policy if exists kp_profiles_read   on public.kp_profiles;
drop policy if exists kp_profiles_insert on public.kp_profiles;
drop policy if exists kp_profiles_update on public.kp_profiles;
create policy kp_profiles_read   on public.kp_profiles for select to authenticated using (user_id = auth.uid() or public.kp_shares_group(user_id));
create policy kp_profiles_insert on public.kp_profiles for insert to authenticated with check (user_id = auth.uid());
create policy kp_profiles_update on public.kp_profiles for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists kp_private_own on public.kp_private;
create policy kp_private_own on public.kp_private for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists kp_groups_read   on public.kp_groups;
drop policy if exists kp_groups_rename on public.kp_groups;
create policy kp_groups_read   on public.kp_groups for select to authenticated using (public.kp_is_member(id, auth.uid()));
create policy kp_groups_rename on public.kp_groups for update to authenticated using (owner = auth.uid()) with check (owner = auth.uid());

drop policy if exists kp_members_read on public.kp_members;
create policy kp_members_read on public.kp_members for select to authenticated using (public.kp_is_member(group_id, auth.uid()));

drop policy if exists kp_bm_read   on public.kp_bookmarks;
drop policy if exists kp_bm_insert on public.kp_bookmarks;
drop policy if exists kp_bm_update on public.kp_bookmarks;
-- yours, or shared with a group you are in and the author is still in
create policy kp_bm_read on public.kp_bookmarks for select to authenticated using (
  user_id = auth.uid()
  or exists (select 1 from unnest(shared_with) g
             where g = any (public.kp_my_groups()) and public.kp_is_member(g, kp_bookmarks.user_id)));
create policy kp_bm_insert on public.kp_bookmarks for insert to authenticated
  with check (user_id = auth.uid() and shared_with <@ public.kp_my_groups());
create policy kp_bm_update on public.kp_bookmarks for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid() and shared_with <@ public.kp_my_groups());

-- table rights: signed-in people only, and only what the rules above allow
revoke all on public.kp_profiles, public.kp_private, public.kp_groups, public.kp_members, public.kp_bookmarks from anon;
revoke all on public.kp_profiles, public.kp_private, public.kp_groups, public.kp_members, public.kp_bookmarks from authenticated;
grant select, insert, update on public.kp_profiles  to authenticated;
grant select, insert, update on public.kp_private   to authenticated;
grant select, update         on public.kp_groups    to authenticated;
grant select                 on public.kp_members   to authenticated;
grant select, insert, update on public.kp_bookmarks to authenticated;

-- ---------- group actions (each checks who is asking) ----------
create or replace function public.kp_create_group(p_name text) returns json
language plpgsql security definer set search_path = public as $$
declare g kp_groups;
begin
  if auth.uid() is null then raise exception 'sign in first'; end if;
  insert into kp_groups (name, owner) values (left(btrim(p_name), 40), auth.uid()) returning * into g;
  insert into kp_members (group_id, user_id) values (g.id, auth.uid());
  return json_build_object('id', g.id, 'name', g.name);
end $$;

create or replace function public.kp_join_group(p_invite text) returns json
language plpgsql security definer set search_path = public as $$
declare g kp_groups;
begin
  if auth.uid() is null then raise exception 'sign in first'; end if;
  select * into g from kp_groups where invite = p_invite;
  if not found then raise exception 'invite not found'; end if;
  insert into kp_members (group_id, user_id) values (g.id, auth.uid()) on conflict do nothing;
  return json_build_object('id', g.id, 'name', g.name);
end $$;

create or replace function public.kp_leave_group(p_group uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from kp_groups where id = p_group and owner = auth.uid()) then
    raise exception 'the owner deletes the group instead of leaving';
  end if;
  delete from kp_members where group_id = p_group and user_id = auth.uid();
  update kp_bookmarks set shared_with = array_remove(shared_with, p_group)
   where user_id = auth.uid() and p_group = any (shared_with);
end $$;

create or replace function public.kp_remove_member(p_group uuid, p_user uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from kp_groups where id = p_group and owner = auth.uid()) then
    raise exception 'only the owner can remove members';
  end if;
  if p_user = auth.uid() then raise exception 'the owner cannot remove themselves'; end if;
  delete from kp_members where group_id = p_group and user_id = p_user;
  update kp_bookmarks set shared_with = array_remove(shared_with, p_group)
   where user_id = p_user and p_group = any (shared_with);
end $$;

create or replace function public.kp_delete_group(p_group uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from kp_groups where id = p_group and owner = auth.uid()) then
    raise exception 'only the owner can delete the group';
  end if;
  update kp_bookmarks set shared_with = array_remove(shared_with, p_group) where p_group = any (shared_with);
  delete from kp_groups where id = p_group;
end $$;

create or replace function public.kp_new_invite(p_group uuid) returns text
language plpgsql security definer set search_path = public as $$
declare v text;
begin
  update kp_groups set invite = replace(gen_random_uuid()::text, '-', '')
   where id = p_group and owner = auth.uid() returning invite into v;
  if v is null then raise exception 'only the owner can change the invite link'; end if;
  return v;
end $$;

-- your groups with their members and names, in one call
create or replace function public.kp_my_group_info() returns json
language sql stable security definer set search_path = public as $$
  select coalesce(json_agg(json_build_object(
           'id', g.id, 'name', g.name, 'owner', g.owner, 'invite', g.invite,
           'members', (select coalesce(json_agg(json_build_object('id', m.user_id, 'name', coalesce(p.name, ''))
                                                order by m.joined_at), '[]')
                         from kp_members m left join kp_profiles p on p.user_id = m.user_id
                        where m.group_id = g.id))
         order by g.created_at), '[]')
    from kp_groups g
   where g.id = any (kp_my_groups())
$$;

revoke all on function public.kp_my_groups(), public.kp_is_member(uuid, uuid), public.kp_shares_group(uuid),
  public.kp_create_group(text), public.kp_join_group(text), public.kp_leave_group(uuid),
  public.kp_remove_member(uuid, uuid), public.kp_delete_group(uuid), public.kp_new_invite(uuid),
  public.kp_my_group_info() from public, anon;
grant execute on function public.kp_my_groups(), public.kp_is_member(uuid, uuid), public.kp_shares_group(uuid),
  public.kp_create_group(text), public.kp_join_group(text), public.kp_leave_group(uuid),
  public.kp_remove_member(uuid, uuid), public.kp_delete_group(uuid), public.kp_new_invite(uuid),
  public.kp_my_group_info() to authenticated;

-- live updates: tell signed-in apps when bookmarks they can see change
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (select 1 from pg_publication_tables
                     where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'kp_bookmarks') then
    execute 'alter publication supabase_realtime add table public.kp_bookmarks';
  end if;
end $$;
