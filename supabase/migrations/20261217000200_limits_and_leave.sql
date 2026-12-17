-- 用量上限檢查與 leave_calendar()
-- 上限數值在 app_limits 表（20261217000100_v1_additions.sql），要調整直接改資料。

-- 1. 建立日曆本：每人擁有的日曆本數量上限
create or replace function public.create_calendar(p_name text, p_color text default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.calendars;
begin
  if auth.uid() is null then
    raise exception 'not signed in' using errcode = '42501';
  end if;

  if (select count(*) from public.calendar_members m
        join public.calendars c on c.id = m.calendar_id and c.deleted_at is null
       where m.user_id = auth.uid() and m.role = 'owner')
     >= public.app_limit('calendars_per_owner') then
    return jsonb_build_object('status', 'limit_reached', 'limit', 'calendars_per_owner',
                              'max', public.app_limit('calendars_per_owner'));
  end if;

  insert into public.calendars (name, color, created_by) values (p_name, p_color, auth.uid())
  returning * into v_row;
  return jsonb_build_object('status', 'ok', 'calendar', to_jsonb(v_row));
end;
$$;

-- 2. 接受邀請：成員上限
create or replace function public.accept_invitation(p_token text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_inv public.calendar_invitations;
begin
  if auth.uid() is null then
    raise exception 'not signed in' using errcode = '42501';
  end if;

  select i.* into v_inv
  from public.calendar_invitations i
  join public.calendars c on c.id = i.calendar_id and c.deleted_at is null
  where i.token = p_token
  for update of i;

  if not found or v_inv.revoked_at is not null or v_inv.expires_at < now() or v_inv.use_count >= v_inv.max_uses then
    return jsonb_build_object('status', 'invalid');
  end if;

  if exists (select 1 from public.calendar_members where calendar_id = v_inv.calendar_id and user_id = auth.uid()) then
    return jsonb_build_object('status', 'ok', 'calendar_id', v_inv.calendar_id, 'already_member', true);
  end if;

  -- TODO(V1.5)：Plus 訂閱者擁有或掛載的日曆本，改用較高的上限
  if (select count(*) from public.calendar_members where calendar_id = v_inv.calendar_id)
     >= public.app_limit('members_per_calendar') then
    return jsonb_build_object('status', 'limit_reached', 'limit', 'members_per_calendar',
                              'max', public.app_limit('members_per_calendar'));
  end if;

  insert into public.calendar_members (calendar_id, user_id, role) values (v_inv.calendar_id, auth.uid(), v_inv.role);
  update public.calendar_invitations set use_count = use_count + 1 where id = v_inv.id;

  return jsonb_build_object('status', 'ok', 'calendar_id', v_inv.calendar_id);
end;
$$;

-- 3. 新增行程：每本行程上限
create or replace function public.check_event_limit()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if (select count(*) from public.events where calendar_id = new.calendar_id and deleted_at is null)
     >= public.app_limit('events_per_calendar') then
    raise exception 'limit_reached: events_per_calendar' using errcode = 'P0001';
  end if;
  return new;
end;
$$;
create trigger events_limit before insert on public.events
  for each row execute function public.check_event_limit();

-- 4. 邀請連結：同時有效的數量上限，使用次數不得超過設定值
create or replace function public.check_invitation_limit()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if (select count(*) from public.calendar_invitations
       where calendar_id = new.calendar_id and revoked_at is null
         and expires_at > now() and use_count < max_uses)
     >= public.app_limit('active_invites_per_cal') then
    raise exception 'limit_reached: active_invites_per_cal' using errcode = 'P0001';
  end if;
  new.max_uses := least(new.max_uses, public.app_limit('invite_max_uses'));
  return new;
end;
$$;
create trigger invitations_limit before insert on public.calendar_invitations
  for each row execute function public.check_invitation_limit();

-- 5. 退出日曆本
-- 非 owner：直接退出。
-- owner：轉給 p_successor（須是成員）→ 加入最久的 editor → 加入最久的 viewer；都沒有就整本軟刪除。
-- 刪除帳號流程之後也要共用 pick_successor()。
create or replace function public.pick_successor(p_calendar_id uuid, p_leaving uuid, p_preferred uuid default null)
returns uuid
language sql
stable
security definer
set search_path = public
as $$
  select user_id from (
    select user_id, 0 as pri, joined_at from public.calendar_members
     where calendar_id = p_calendar_id and user_id = p_preferred and user_id <> p_leaving
    union all
    select user_id, 1, joined_at from public.calendar_members
     where calendar_id = p_calendar_id and role = 'editor' and user_id <> p_leaving
    union all
    select user_id, 2, joined_at from public.calendar_members
     where calendar_id = p_calendar_id and role = 'viewer' and user_id <> p_leaving
  ) s
  order by pri, joined_at
  limit 1;
$$;

create or replace function public.leave_calendar(p_calendar_id uuid, p_successor uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text;
  v_next uuid;
  v_name text;
begin
  select role into v_role from public.calendar_members
   where calendar_id = p_calendar_id and user_id = auth.uid() for update;
  if v_role is null then
    raise exception 'not a member' using errcode = '42501';
  end if;

  if v_role <> 'owner' then
    delete from public.calendar_members where calendar_id = p_calendar_id and user_id = auth.uid();
    return jsonb_build_object('status', 'left');
  end if;

  v_next := public.pick_successor(p_calendar_id, auth.uid(), p_successor);
  select name into v_name from public.calendars where id = p_calendar_id;

  if v_next is null then
    update public.calendars set deleted_at = now() where id = p_calendar_id;
    delete from public.calendar_members where calendar_id = p_calendar_id and user_id = auth.uid();
    return jsonb_build_object('status', 'deleted');
  end if;

  update public.calendar_members set role = 'owner' where calendar_id = p_calendar_id and user_id = v_next;
  delete from public.calendar_members where calendar_id = p_calendar_id and user_id = auth.uid();

  insert into public.notification_outbox (user_id, kind, payload)
  values (v_next, 'calendar_transferred',
          jsonb_build_object('calendar_id', p_calendar_id, 'calendar_name', v_name, 'from', auth.uid()));

  return jsonb_build_object('status', 'transferred', 'new_owner', v_next);
end;
$$;

revoke all on function public.leave_calendar(uuid, uuid) from public, anon;
grant execute on function public.leave_calendar(uuid, uuid) to authenticated;
revoke all on function public.pick_successor(uuid, uuid, uuid) from public, anon, authenticated;
revoke all on function public.check_event_limit() from public, anon, authenticated;
revoke all on function public.check_invitation_limit() from public, anon, authenticated;
