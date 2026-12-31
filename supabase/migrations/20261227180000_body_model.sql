-- How someone's 3D model looks: which figure, slim to broad, hair, the colour
-- its skin is drawn in, and how wide shoulders, waist and hips are next to the
-- plain model's. Words and numbers only; photos are read on the phone and never
-- sent here. Row level security on the table already limits each person to their
-- own row, and a new column inherits it.

-- Changing a table waits for whoever is reading it, and everyone after that
-- waits too. After three seconds this gives up instead, and can be run again.
set lock_timeout = '3s';

alter table public.profiles
  add column if not exists model jsonb
    check (model is null or (jsonb_typeof(model) = 'object' and pg_column_size(model) < 1024));

reset lock_timeout;
