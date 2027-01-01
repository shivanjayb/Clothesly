-- Lets someone delete their own account, which both app stores require.
-- `profiles` and `clothes` rows go with it (on delete cascade). Photo files can
-- only be deleted through the storage API, so the app does that first, and this
-- refuses to run while any are left: nothing may outlive the account.
create or replace function public.delete_my_account()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := auth.uid();
begin
  if me is null then
    raise exception 'not signed in' using errcode = '42501';
  end if;
  if exists (
    select 1 from storage.objects
    where bucket_id = 'clothes' and (storage.foldername(name))[1] = me::text
  ) then
    raise exception 'delete the photos first' using errcode = '55000';
  end if;
  delete from auth.users where id = me;
end;
$$;

revoke execute on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
