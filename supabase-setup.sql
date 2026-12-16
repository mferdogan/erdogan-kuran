-- Quran Reader: shared bookmarks
-- Run this in your Supabase project's SQL Editor. Safe to run again: it updates what is there.
--
-- How it stays private:
--   * Each shared list is one row, found only by its random 20-character code.
--   * The table itself is locked: nobody can list, read or write it directly.
--   * The app can only call qr_sync(code, ...), which touches that one list.
--   * People who never start or join a list send nothing here at all.
--
-- Who can change what:
--   * A bookmark belongs to the person whose id is in its "who" field.
--   * Only that person's app can change or remove it. Changes from anyone else are ignored.
--   * Bookmarks made before owners existed (no "who") can be changed or claimed by anyone.
--   Note: there are no sign-in accounts, so this protects against the normal app and older
--   versions of it, not against someone who rewrites the app on purpose.

create table if not exists public.qr_groups (
  code        text primary key check (code ~ '^[a-z0-9]{20}$'),
  marks       jsonb not null default '[]'::jsonb,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

alter table public.qr_groups enable row level security;
-- No policies on purpose: direct table access is refused for everyone.
revoke all on public.qr_groups from anon, authenticated;

-- The earlier version took three arguments; replace it so there is only one qr_sync.
drop function if exists public.qr_sync(text, jsonb, boolean);

-- Merge the caller's bookmarks into the shared list and return the result.
-- Each bookmark is {id, s, a, t, who?, by?, del?}. For every id the newest change (largest t) wins,
-- except that a bookmark owned by someone else is never changed by this caller.
create or replace function public.qr_sync(p_code text, p_marks jsonb, p_create boolean default true, p_who text default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  cur    jsonb;
  merged jsonb;
begin
  if p_code is null or p_code !~ '^[a-z0-9]{20}$' then
    raise exception 'invalid code';
  end if;
  if p_marks is null or jsonb_typeof(p_marks) <> 'array' or jsonb_array_length(p_marks) > 5000 then
    raise exception 'invalid bookmarks';
  end if;
  if p_who is not null and p_who !~ '^[0-9a-f]{16}$' then
    raise exception 'invalid person';
  end if;

  if p_create then
    insert into qr_groups(code) values (p_code) on conflict (code) do nothing;
  end if;

  select marks into cur from qr_groups where code = p_code for update;
  if not found then
    raise exception 'not found';
  end if;

  with
  stored as (            -- what the list holds now, newest version of each id
    select distinct on (x->>'id') x as e
    from jsonb_array_elements(cur) x
    where jsonb_typeof(x) = 'object' and x ? 'id' and x ? 's' and x ? 'a' and jsonb_typeof(x->'t') = 'number'
    order by x->>'id', (x->>'t')::bigint desc
  ),
  incoming as (          -- what the caller sent: only their own bookmarks or ones with no owner
    select distinct on (x->>'id') x as e
    from jsonb_array_elements(p_marks) x
    where jsonb_typeof(x) = 'object' and x ? 'id' and x ? 's' and x ? 'a' and jsonb_typeof(x->'t') = 'number'
      and (not x ? 'who' or x->>'who' = p_who)
    order by x->>'id', (x->>'t')::bigint desc
  ),
  combined as (
    select case
      when i.e is null then s.e                                            -- nothing new from caller
      when s.e is null then i.e                                            -- a new bookmark
      when s.e ? 'who' and (p_who is null or s.e->>'who' <> p_who) then s.e -- someone else's: keep theirs
      when (i.e->>'t')::bigint > (s.e->>'t')::bigint then i.e              -- newer change wins
      else s.e end as e
    from stored s full join incoming i on s.e->>'id' = i.e->>'id'
  )
  select coalesce(jsonb_agg(e order by (e->>'t')::bigint), '[]'::jsonb) into merged from combined;

  if merged is distinct from cur then
    update qr_groups set marks = merged, updated_at = now() where code = p_code;
  end if;
  return merged;
end;
$$;

revoke all on function public.qr_sync(text, jsonb, boolean, text) from public;
grant execute on function public.qr_sync(text, jsonb, boolean, text) to anon, authenticated;
