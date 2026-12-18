-- FAMILY TREE: backend setup for Supabase
-- 1. Change the email on the line marked  <-- YOUR EMAIL
-- 2. Supabase dashboard > SQL Editor > New query > paste all of this > Run
-- Safe to run more than once.

-- Who is allowed in ---------------------------------------------------------
create table if not exists public.family_access (
  email    text primary key check (email = lower(email)),
  role     text not null default 'viewer' check (role in ('owner','editor','viewer')),
  added_at timestamptz not null default now()
);

do $$
declare
  owner_email text := 'PUT-YOUR-EMAIL-HERE';   -- <-- YOUR EMAIL
begin
  if owner_email like 'PUT-%' then
    raise exception 'Replace PUT-YOUR-EMAIL-HERE with your own email, then run again.';
  end if;
  insert into public.family_access (email, role)
  values (lower(trim(owner_email)), 'owner')
  on conflict (email) do update set role = 'owner';
end $$;

-- The signed-in person's role (null = not on the family list)
create or replace function public.family_role() returns text
language sql stable security definer set search_path = '' as $$
  select role from public.family_access
  where email = lower(coalesce(auth.jwt() ->> 'email', ''))
$$;

-- People and how they are related -------------------------------------------
create table if not exists public.people (
  id         uuid primary key default gen_random_uuid(),
  full_name  text not null check (length(trim(full_name)) > 0),
  called     text,                -- what the family calls them: Ajji, Mama...
  gender     text check (gender in ('female','male')),
  born       text,                -- free text: "1952" or "12 March 1952"
  died       text,
  deceased   boolean not null default false,
  place      text,
  notes      text,
  photo_path text,
  created_at timestamptz not null default now()
);

-- the drawing picked for someone without a photo, e.g. 'bun:1'
alter table public.people add column if not exists avatar text;

-- hand-set order among brothers and sisters (1 = eldest); empty means "go by birth year"
alter table public.people add column if not exists sibling_rank integer;

create table if not exists public.parent_child (
  parent_id uuid not null references public.people(id) on delete cascade,
  child_id  uuid not null references public.people(id) on delete cascade,
  primary key (parent_id, child_id),
  check (parent_id <> child_id)
);

create table if not exists public.partners (
  a_id uuid not null references public.people(id) on delete cascade,
  b_id uuid not null references public.people(id) on delete cascade,
  primary key (a_id, b_id),
  check (a_id < b_id)
);

create table if not exists public.media (
  id         uuid primary key default gen_random_uuid(),
  person_id  uuid not null references public.people(id) on delete cascade,
  path       text not null unique,
  name       text,
  mime       text,
  caption    text,
  created_at timestamptz not null default now()
);

create index if not exists parent_child_child_idx on public.parent_child (child_id);
create index if not exists partners_b_idx on public.partners (b_id);
create index if not exists media_person_idx on public.media (person_id);

-- Nobody can be their own ancestor
create or replace function public.block_family_loops() returns trigger
language plpgsql set search_path = '' as $$
begin
  if exists (
    with recursive down(id) as (
      select new.child_id
      union
      select pc.child_id from public.parent_child pc join down on pc.parent_id = down.id
    )
    select 1 from down where id = new.parent_id
  ) then
    raise exception 'That would make someone their own ancestor.';
  end if;
  return new;
end $$;

drop trigger if exists no_family_loops on public.parent_child;
create trigger no_family_loops before insert or update on public.parent_child
  for each row execute function public.block_family_loops();

-- Privacy: signed-in family only --------------------------------------------
revoke all on public.family_access, public.people, public.parent_child,
              public.partners, public.media from anon;
grant usage on schema public to authenticated;
grant select, insert, update, delete on public.family_access, public.people,
      public.parent_child, public.partners, public.media to authenticated;
revoke all on function public.family_role() from public, anon;
grant execute on function public.family_role() to authenticated;

alter table public.family_access enable row level security;
alter table public.people        enable row level security;
alter table public.parent_child  enable row level security;
alter table public.partners      enable row level security;
alter table public.media         enable row level security;

do $$
declare t text;
begin
  foreach t in array array['people','parent_child','partners','media'] loop
    execute format('drop policy if exists family_read on public.%I', t);
    execute format('drop policy if exists family_write on public.%I', t);
    execute format($f$create policy family_read on public.%I for select to authenticated
      using ((select public.family_role()) is not null)$f$, t);
    execute format($f$create policy family_write on public.%I for all to authenticated
      using ((select public.family_role()) in ('owner','editor'))
      with check ((select public.family_role()) in ('owner','editor'))$f$, t);
  end loop;
end $$;

drop policy if exists access_read   on public.family_access;
drop policy if exists access_add    on public.family_access;
drop policy if exists access_change on public.family_access;
drop policy if exists access_remove on public.family_access;
create policy access_read on public.family_access for select to authenticated
  using ((select public.family_role()) = 'owner'
         or email = lower(coalesce(auth.jwt() ->> 'email', '')));
create policy access_add on public.family_access for insert to authenticated
  with check ((select public.family_role()) = 'owner' and role <> 'owner');
create policy access_change on public.family_access for update to authenticated
  using ((select public.family_role()) = 'owner' and role <> 'owner')
  with check (role <> 'owner');
create policy access_remove on public.family_access for delete to authenticated
  using ((select public.family_role()) = 'owner' and role <> 'owner');

-- Private storage for photos, videos, voice notes and documents -------------
insert into storage.buckets (id, name, public, file_size_limit)
values ('family-media', 'family-media', false, 52428800)
on conflict (id) do update set public = false;

drop policy if exists family_media_read   on storage.objects;
drop policy if exists family_media_add    on storage.objects;
drop policy if exists family_media_remove on storage.objects;
create policy family_media_read on storage.objects for select to authenticated
  using (bucket_id = 'family-media' and (select public.family_role()) is not null);
create policy family_media_add on storage.objects for insert to authenticated
  with check (bucket_id = 'family-media' and (select public.family_role()) in ('owner','editor'));
create policy family_media_remove on storage.objects for delete to authenticated
  using (bucket_id = 'family-media' and (select public.family_role()) in ('owner','editor'));

select 'Family tree backend is ready' as status;
