-- Quran Reader: shared bookmarks
-- Run this once in your Supabase project's SQL Editor.
--
-- How it stays private:
--   * Each shared list is one row, found only by its random 20-character code.
--   * The table itself is locked: nobody can list, read or write it directly.
--   * The app can only call qr_sync(code, ...), which touches that one list.
--   * People who never start or join a list send nothing here at all.

create table if not exists public.qr_groups (
  code        text primary key check (code ~ '^[a-z0-9]{20}$'),
  marks       jsonb not null default '[]'::jsonb,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

alter table public.qr_groups enable row level security;
-- No policies on purpose: direct table access is refused for everyone.
revoke all on public.qr_groups from anon, authenticated;

-- Merge the caller's bookmarks into the shared list and return the result.
-- Each bookmark is {id, s, a, t, del?}; for every id the newest change (largest t) wins,
-- so adds, moves and removals from different people combine cleanly.
create or replace function public.qr_sync(p_code text, p_marks jsonb, p_create boolean default true)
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

  if p_create then
    insert into qr_groups(code) values (p_code) on conflict (code) do nothing;
  end if;

  select marks into cur from qr_groups where code = p_code for update;
  if not found then
    raise exception 'not found';
  end if;

  select coalesce(jsonb_agg(latest.e order by (latest.e->>'t')::bigint), '[]'::jsonb)
    into merged
  from (
    select distinct on (x.e->>'id') x.e
    from (
      select jsonb_array_elements(cur) as e
      union all
      select jsonb_array_elements(p_marks)
    ) x
    where jsonb_typeof(x.e) = 'object'
      and x.e ? 'id' and x.e ? 's' and x.e ? 'a'
      and jsonb_typeof(x.e->'t') = 'number'
    order by x.e->>'id', (x.e->>'t')::bigint desc
  ) latest;

  if merged is distinct from cur then
    update qr_groups set marks = merged, updated_at = now() where code = p_code;
  end if;
  return merged;
end;
$$;

revoke all on function public.qr_sync(text, jsonb, boolean) from public;
grant execute on function public.qr_sync(text, jsonb, boolean) to anon, authenticated;
