-- The outfit collection behind "Ideas": garments, whole looks, and a version so
-- phones only fetch it when it changed. Everyone may read it, signed in or not.
-- Nobody can write to it through the app: it only changes with a migration.
create table if not exists public.catalog_garments (
  id text primary key,
  name text not null check (char_length(name) between 1 and 60),
  type text not null,
  who text not null check (who in ('men', 'women', 'all')),
  material text not null,
  cut text, -- null when it comes in every cut
  low smallint not null, -- the air it suits with nothing over it, in Celsius
  high smallint not null check (high > low),
  formality smallint not null check (formality between 1 and 5),
  vibes text[] not null default '{}',
  occasions text[] not null,
  colors text[] not null default '{}', -- empty when the name says it
  places text[] not null default '{}', -- where it is traditional dress
  seasons text[] not null default '{}',
  rain smallint not null check (rain between 0 and 2), -- 0 spoilt by it, 2 keeps it off
  wind smallint not null check (wind between 0 and 2),
  warmth smallint not null default 0, -- degrees a layer is worth
  photo text -- its name in assets/photos.json, when that shows this very garment
);

create table if not exists public.catalog_outfits (
  id text primary key,
  name text not null check (char_length(name) between 1 and 160),
  who text not null check (who in ('men', 'women')),
  place text, -- the tradition it belongs to
  low smallint not null,
  high smallint not null check (high > low),
  occasions text[] not null check (cardinality(occasions) > 0),
  pieces jsonb not null check (jsonb_typeof(pieces) = 'array' and jsonb_array_length(pieces) between 1 and 8),
  rain smallint not null check (rain between 0 and 2)
);

create table if not exists public.catalog_version (
  id boolean primary key default true check (id), -- there is only ever one row
  version integer not null,
  published_at timestamptz not null default now()
);

alter table public.catalog_garments enable row level security;
alter table public.catalog_outfits enable row level security;
alter table public.catalog_version enable row level security;

drop policy if exists "Everyone can read the catalog garments" on public.catalog_garments;
create policy "Everyone can read the catalog garments" on public.catalog_garments
  for select to anon, authenticated using (true);
drop policy if exists "Everyone can read the catalog outfits" on public.catalog_outfits;
create policy "Everyone can read the catalog outfits" on public.catalog_outfits
  for select to anon, authenticated using (true);
drop policy if exists "Everyone can read the catalog version" on public.catalog_version;
create policy "Everyone can read the catalog version" on public.catalog_version
  for select to anon, authenticated using (true);

revoke all on public.catalog_garments, public.catalog_outfits, public.catalog_version from anon, authenticated;
grant select on public.catalog_garments, public.catalog_outfits, public.catalog_version to anon, authenticated;
