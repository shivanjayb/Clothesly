-- When each field of a piece or a profile was last changed: {"name": "2026-…"}.
-- A phone that was offline looks here before it sends an old edit, so the later
-- edit of a field wins. The app works without this column; then the edit that
-- arrives last wins.

-- Changing a table waits for whoever is reading it, and everyone after that
-- waits too. After three seconds this gives up instead, and can be run again.
set lock_timeout = '3s';

alter table public.clothes
  add column if not exists edited_at jsonb not null default '{}';
alter table public.profiles
  add column if not exists edited_at jsonb not null default '{}';

-- An edit counts from when it arrives, unless the phone says it was made before
-- that. A time still to come is not believed.
create or replace function public.note_edits()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.edited_at := old.edited_at || coalesce(
    (select jsonb_object_agg(field.key, case
       when new.edited_at -> field.key is distinct from old.edited_at -> field.key
         then least((new.edited_at ->> field.key)::timestamptz, now())
       else now()
     end)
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

reset lock_timeout;
