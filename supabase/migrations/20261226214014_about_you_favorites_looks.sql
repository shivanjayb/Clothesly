-- What people choose to say about themselves, used only to suggest clothes.
-- Every column is optional. Row level security on `profiles` already limits
-- each person to their own row, and new columns inherit it.
alter table public.profiles
  add column if not exists birth_year smallint check (birth_year between 1900 and 2100),
  add column if not exists gender text check (gender in ('woman', 'man', 'nonbinary')),
  add column if not exists ethnicity text check (char_length(ethnicity) <= 60),
  add column if not exists job text check (char_length(job) <= 80),
  add column if not exists height_cm numeric(5, 1) check (height_cm between 90 and 250),
  add column if not exists weight_kg numeric(5, 1) check (weight_kg between 25 and 350);

alter table public.clothes
  add column if not exists favorite boolean not null default false;

-- Outfits people keep. `pieces` is a copy of each piece's id, name, category
-- and picture, so a look survives when a piece leaves the wardrobe.
create table if not exists public.saved_looks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  name text not null check (char_length(name) between 1 and 80),
  occasion text check (char_length(occasion) <= 40),
  pieces jsonb not null check (jsonb_typeof(pieces) = 'array' and jsonb_array_length(pieces) between 1 and 12),
  created_at timestamptz not null default now()
);
create index if not exists saved_looks_user_created on public.saved_looks (user_id, created_at desc);

alter table public.saved_looks enable row level security;

create policy "Users can view own looks" on public.saved_looks
  for select to authenticated using ((select auth.uid()) = user_id);
create policy "Users can add own looks" on public.saved_looks
  for insert to authenticated with check ((select auth.uid()) = user_id);
create policy "Users can update own looks" on public.saved_looks
  for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy "Users can delete own looks" on public.saved_looks
  for delete to authenticated using ((select auth.uid()) = user_id);

revoke all on public.saved_looks from anon;
grant select, insert, update, delete on public.saved_looks to authenticated;
