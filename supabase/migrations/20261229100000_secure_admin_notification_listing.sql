-- Restrict notification listing to the currently authenticated administrator.
-- A caller-supplied administrator UUID is not an authorization credential.
create or replace function public.admin_list_notifications(p_admin_id uuid)
returns table(id uuid,user_id uuid,title text,message text,type text,is_read boolean,created_at timestamptz)
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if auth.uid() is null
     or auth.uid() <> p_admin_id
     or not (select private.is_admin()) then
    raise exception 'Administrator access required';
  end if;

  return query
    select n.id,n.user_id,n.title,n.message,n.type,n.is_read,n.created_at
    from public.notifications as n
    order by n.created_at desc
    limit 200;
end;
$function$;

revoke all on function public.admin_list_notifications(uuid) from public, anon;
grant execute on function public.admin_list_notifications(uuid) to authenticated;
