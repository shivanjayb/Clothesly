-- When each field of a piece or a profile was last changed: {"name": "2026-…"}.
-- A phone that was offline looks here before it sends an old edit, so the later
-- edit of a field wins. The app works without this column; then the edit that
-- arrives last wins.
alter table public.clothes
  add column if not exists edited_at jsonb not null default '{}';
alter table public.profiles
  add column if not exists edited_at jsonb not null default '{}';

-- The database writes it, so a phone can't get it wrong.
create or replace function public.note_edits()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.edited_at := old.edited_at || coalesce(
    (select jsonb_object_agg(field.key, now())
     from jsonb_each(to_jsonb(new)) as field
     where field.key not in ('edited_at', 'updated_at')
       and field.value is distinct from to_jsonb(old) -> field.key),
    '{}'
  );
  return new;
end;
$$;

create or replace trigger note_edits
  before update on public.clothes
  for each row execute function public.note_edits();
create or replace trigger note_edits
  before update on public.profiles
  for each row execute function public.note_edits();
