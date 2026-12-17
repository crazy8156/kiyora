-- 成員列表（含顯示名稱）與角色變更
-- calendar_members.user_id 參照 auth.users，PostgREST 無法直接嵌入 profiles，所以用 RPC 組好回傳。

create or replace function public.list_members(p_calendar_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.has_calendar_role(p_calendar_id, 'viewer') then
    raise exception 'permission denied for calendar %', p_calendar_id using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'user_id', m.user_id,
             'role', m.role,
             'color', m.color,
             'joined_at', m.joined_at,
             'display_name', coalesce(nullif(p.display_name, ''), '成員'),
             'is_me', m.user_id = auth.uid()
           ) order by m.joined_at)
    from public.calendar_members m
    left join public.profiles p on p.id = m.user_id
    where m.calendar_id = p_calendar_id
  ), '[]'::jsonb);
end;
$$;

-- owner 把其他成員設為 editor / viewer；轉交 owner 走 leave_calendar
create or replace function public.set_member_role(p_calendar_id uuid, p_user_id uuid, p_role text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.has_calendar_role(p_calendar_id, 'owner') then
    raise exception 'only owner can change roles' using errcode = '42501';
  end if;
  if p_role not in ('editor', 'viewer') then
    raise exception 'invalid role %', p_role using errcode = '22023';
  end if;
  if p_user_id = auth.uid() then
    raise exception 'cannot change own role' using errcode = '22023';
  end if;

  update public.calendar_members set role = p_role
  where calendar_id = p_calendar_id and user_id = p_user_id and role <> 'owner';
  if not found then
    return jsonb_build_object('status', 'not_found');
  end if;
  return jsonb_build_object('status', 'ok');
end;
$$;

revoke all on function public.list_members(uuid) from public, anon;
revoke all on function public.set_member_role(uuid, uuid, text) from public, anon;
grant execute on function public.list_members(uuid) to authenticated;
grant execute on function public.set_member_role(uuid, uuid, text) to authenticated;
