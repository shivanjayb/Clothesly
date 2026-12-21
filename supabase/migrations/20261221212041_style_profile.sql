-- What someone's photos said about them, in words. The photos are read on the
-- phone and never sent here. Row level security on both tables already limits
-- each person to their own rows, and new columns inherit it.
alter table public.profiles
  add column if not exists face_shape text
    check (face_shape in ('oval', 'round', 'square', 'oblong', 'heart', 'diamond')),
  add column if not exists skin_depth text
    check (skin_depth in ('light', 'medium', 'brown', 'deep')),
  add column if not exists undertone text
    check (undertone in ('cool', 'neutral', 'warm')),
  add column if not exists body_shape text
    check (body_shape in ('rectangle', 'triangle', 'invertedTriangle', 'hourglass', 'oval')),
  add column if not exists wears text
    check (wears in ('menswear', 'womenswear', 'both'));

-- Who took the photo in image_url, and the page to credit.
alter table public.clothes
  add column if not exists image_credit text,
  add column if not exists image_source text;
