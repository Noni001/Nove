-- Align admin RPC audit writes with the current public.audit_logs schema.
-- Applied to project brjcxksvpuasywlxhrgg on 2026-12-28.

create or replace function public.admin_send_notification(
  p_recipient text,
  p_user_id uuid,
  p_admin_id uuid,
  p_type text,
  p_title text,
  p_message text
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_count integer := 0;
begin
  if p_admin_id is null or not exists (
    select 1 from public.profiles where id = p_admin_id and role = 'admin'
  ) then
    raise exception 'Admin authorization required';
  end if;
  if nullif(trim(p_title), '') is null or nullif(trim(p_message), '') is null then
    raise exception 'Title and message are required';
  end if;
  if p_recipient = 'specific' then
    if p_user_id is null then raise exception 'User ID is required'; end if;
    if not exists (select 1 from auth.users where id = p_user_id) then raise exception 'User not found'; end if;
    insert into public.notifications(user_id,title,message,type)
    values(p_user_id,trim(p_title),trim(p_message),lower(coalesce(p_type,'system')));
    v_count := 1;
  elsif p_recipient = 'all' then
    insert into public.notifications(user_id,title,message,type)
    select id,trim(p_title),trim(p_message),lower(coalesce(p_type,'system'))
    from auth.users;
    get diagnostics v_count = row_count;
  else
    raise exception 'Unsupported recipient group';
  end if;
  insert into public.audit_logs(actor_id,action,target_user_id,metadata)
  values(p_admin_id,'send_notification',p_user_id,
    jsonb_build_object('recipient',p_recipient,'type',p_type,'title',trim(p_title),'recipient_count',v_count));
  return v_count;
end;
$$;

create or replace function public.admin_send_notification(
  p_user_id uuid,
  p_admin_id uuid,
  p_title text,
  p_message text,
  p_type text default 'admin'
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare v_id uuid;
begin
 if p_admin_id is null or not exists(select 1 from public.profiles where id=p_admin_id and role='admin') then
   raise exception 'Unauthorized';
 end if;
 if nullif(trim(p_title),'') is null then raise exception 'Title is required'; end if;
 if nullif(trim(p_message),'') is null then raise exception 'Message is required'; end if;
 if not exists(select 1 from public.profiles where id=p_user_id) then raise exception 'User not found'; end if;
 insert into public.notifications(user_id,title,message,type,is_read,created_at)
 values(p_user_id,trim(p_title),trim(p_message),coalesce(nullif(trim(p_type),''),'admin'),false,now())
 returning id into v_id;
 insert into public.audit_logs(actor_id,action,target_user_id,metadata)
 values(p_admin_id,'send_notification',p_user_id,
   jsonb_build_object('notification_id',v_id,'title',trim(p_title),'type',coalesce(nullif(trim(p_type),''),'admin')));
 return v_id;
end;
$$;

create or replace function public.admin_set_site_setting(
  p_key text,
  p_value jsonb,
  p_admin_id uuid
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_admin_id is null or not exists (
    select 1 from public.profiles where id=p_admin_id and role='admin'
  ) then
    raise exception 'Admin authorization required';
  end if;
  if p_key is null or length(trim(p_key))=0 then
    raise exception 'Setting key is required';
  end if;
  insert into public.site_settings(key,value,updated_at)
  values (p_key,p_value,now())
  on conflict (key) do update set value=excluded.value,updated_at=now();
  insert into public.audit_logs(actor_id,action,metadata)
  values(p_admin_id,'update_site_setting',jsonb_build_object('key',p_key));
end;
$$;
