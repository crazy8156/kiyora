-- 清曆 Kiyora V1 base schema（依「清曆 V1 後端規格」重寫）
-- 原則：寫入行程一律走 RPC；權限集中在 has_calendar_role()；同步靠 sync_seq 增量拉取。

create extension if not exists pgcrypto;

-- ───────────────────────── 共用 ─────────────────────────
create sequence if not exists public.sync_seq;

create or replace function public.touch_sync()
returns trigger
language plpgsql
as $$
begin
  new.sync_seq := nextval('public.sync_seq');
  new.updated_at := now();
  return new;
end;
$$;

-- ───────────────────────── 資料表 ─────────────────────────
create table public.profiles (
  id           uuid primary key references auth.users (id) on delete cascade,
  display_name text not null default '',
  timezone     text not null default 'Asia/Taipei',
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

create table public.calendars (
  id          uuid primary key default gen_random_uuid(),
  name        text not null check (length(name) between 1 and 50),
  color       text,
  is_private  boolean not null default false,
  created_by  uuid references auth.users (id) on delete set null default auth.uid(),
  sync_seq    bigint not null default 0,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  deleted_at  timestamptz
);

create table public.calendar_members (
  calendar_id uuid not null references public.calendars (id) on delete cascade,
  user_id     uuid not null references auth.users (id) on delete cascade,
  role        text not null check (role in ('owner', 'editor', 'viewer')),
  color       text,                    -- 這位成員在這本日曆的顯示顏色
  visible     boolean not null default true,
  joined_at   timestamptz not null default now(),
  sync_seq    bigint not null default 0,
  updated_at  timestamptz not null default now(),
  primary key (calendar_id, user_id)
);
create index calendar_members_user_idx on public.calendar_members (user_id);

create table public.calendar_invitations (
  id          uuid primary key default gen_random_uuid(),
  calendar_id uuid not null references public.calendars (id) on delete cascade,
  token       text not null unique default encode(gen_random_bytes(32), 'hex'),  -- 64 字元
  role        text not null default 'editor' check (role in ('editor', 'viewer')),
  max_uses    integer not null default 10 check (max_uses > 0),
  use_count   integer not null default 0,
  expires_at  timestamptz not null default now() + interval '7 days',
  revoked_at  timestamptz,
  created_by  uuid references auth.users (id) on delete set null default auth.uid(),
  created_at  timestamptz not null default now()
);

create table public.events (
  id             uuid primary key default gen_random_uuid(),
  calendar_id    uuid not null references public.calendars (id) on delete cascade,
  title          text not null check (length(title) between 1 and 200),
  location       text,
  notes          text,
  start_at       timestamptz,
  end_at         timestamptz,
  start_date     date,
  end_date       date,                 -- 全天行程，含當天
  tz             text not null default 'Asia/Taipei',
  rrule          text,                 -- RFC 5545，由 App 組裝與展開
  recurrence_end timestamptz,          -- 展開上限，給期間查詢用
  version        integer not null default 1,
  created_by     uuid references auth.users (id) on delete set null default auth.uid(),
  updated_by     uuid references auth.users (id) on delete set null default auth.uid(),
  sync_seq       bigint not null default 0,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  deleted_at     timestamptz,
  constraint events_time_kind check (
    (start_at is not null and end_at is not null and start_date is null and end_date is null and end_at >= start_at)
    or
    (start_at is null and end_at is null and start_date is not null and end_date is not null and end_date >= start_date)
  )
);
create index events_calendar_seq_idx on public.events (calendar_id, sync_seq);
create index events_calendar_start_idx on public.events (calendar_id, start_at);
create index events_calendar_date_idx on public.events (calendar_id, start_date);

create table public.event_exceptions (
  id             uuid primary key default gen_random_uuid(),
  event_id       uuid not null references public.events (id) on delete cascade,
  calendar_id    uuid not null references public.calendars (id) on delete cascade,
  original_start timestamptz not null,  -- 被改的是哪一次
  is_cancelled   boolean not null default false,
  title          text,
  start_at       timestamptz,
  end_at         timestamptz,
  sync_seq       bigint not null default 0,
  updated_at     timestamptz not null default now(),
  deleted_at     timestamptz,
  unique (event_id, original_start)
);
create index event_exceptions_calendar_seq_idx on public.event_exceptions (calendar_id, sync_seq);

create table public.event_changes (
  id             bigserial primary key,
  event_id       uuid not null references public.events (id) on delete cascade,
  calendar_id    uuid not null references public.calendars (id) on delete cascade,
  version        integer not null,      -- 改完之後的版本
  changed_fields text[] not null,
  before         jsonb not null,
  after          jsonb not null,
  changed_by     uuid references auth.users (id) on delete set null,
  changed_at     timestamptz not null default now()
);
create index event_changes_event_idx on public.event_changes (event_id, version);

create table public.event_reminders (
  id             uuid primary key default gen_random_uuid(),
  event_id       uuid not null references public.events (id) on delete cascade,
  user_id        uuid not null references auth.users (id) on delete cascade default auth.uid(),
  minutes_before integer not null check (minutes_before between 0 and 40320),
  unique (event_id, user_id, minutes_before)
);

create table public.devices (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references auth.users (id) on delete cascade default auth.uid(),
  platform   text not null check (platform in ('ios', 'android', 'web')),
  token      text not null unique,
  updated_at timestamptz not null default now()
);

create table public.holidays (
  pack       text not null default 'TW',   -- ISO 國碼或內容包代碼
  date       date not null,
  name       text not null,
  is_holiday boolean not null default true, -- true = 放假（含補假）
  note       text,
  primary key (pack, date, name)
);

create table public.notification_outbox (
  id         bigserial primary key,
  user_id    uuid not null references auth.users (id) on delete cascade,
  kind       text not null,
  payload    jsonb not null default '{}',
  created_at timestamptz not null default now(),
  sent_at    timestamptz
);
create index notification_outbox_pending_idx on public.notification_outbox (created_at) where sent_at is null;

-- sync_seq / updated_at
create trigger calendars_touch        before insert or update on public.calendars        for each row execute function public.touch_sync();
create trigger calendar_members_touch before insert or update on public.calendar_members for each row execute function public.touch_sync();
create trigger events_touch           before insert or update on public.events           for each row execute function public.touch_sync();
create trigger event_exceptions_touch before insert or update on public.event_exceptions for each row execute function public.touch_sync();

-- ───────────────────────── 權限函式 ─────────────────────────
create or replace function public.role_rank(p_role text)
returns integer
language sql
immutable
as $$ select case p_role when 'owner' then 3 when 'editor' then 2 when 'viewer' then 1 else 0 end $$;

-- security definer：避免 calendar_members 的 RLS 檢查時遞迴查自己
create or replace function public.has_calendar_role(p_calendar_id uuid, p_min_role text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.calendar_members m
    join public.calendars c on c.id = m.calendar_id and c.deleted_at is null
    where m.calendar_id = p_calendar_id
      and m.user_id = auth.uid()
      and public.role_rank(m.role) >= public.role_rank(p_min_role)
  );
$$;

-- ───────────────────────── 自動建立 ─────────────────────────
-- 建立日曆本的人自動成為 owner
create or replace function public.add_calendar_owner()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.created_by is not null then
    insert into public.calendar_members (calendar_id, user_id, role)
    values (new.id, new.created_by, 'owner')
    on conflict do nothing;
  end if;
  return new;
end;
$$;
create trigger calendars_add_owner after insert on public.calendars
  for each row execute function public.add_calendar_owner();

-- 註冊時建立 profile 與一本「私人」日曆
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.profiles (id, display_name)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'display_name', split_part(coalesce(new.email, ''), '@', 1)));

  insert into public.calendars (name, is_private, created_by)
  values ('私人', true, new.id);
  return new;
end;
$$;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- ───────────────────────── RLS ─────────────────────────
alter table public.profiles             enable row level security;
alter table public.calendars            enable row level security;
alter table public.calendar_members     enable row level security;
alter table public.calendar_invitations enable row level security;
alter table public.events               enable row level security;
alter table public.event_exceptions     enable row level security;
alter table public.event_changes        enable row level security;
alter table public.event_reminders      enable row level security;
alter table public.devices              enable row level security;
alter table public.holidays             enable row level security;
alter table public.notification_outbox  enable row level security;  -- 不開任何 policy：只有 service role 能碰

-- profiles：自己，以及同本日曆的成員
create policy profiles_select on public.profiles for select to authenticated using (
  id = auth.uid() or exists (
    select 1 from public.calendar_members a
    join public.calendar_members b on a.calendar_id = b.calendar_id
    where a.user_id = auth.uid() and b.user_id = profiles.id
  )
);
create policy profiles_update on public.profiles for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

-- calendars
create policy calendars_select on public.calendars for select to authenticated
  using (deleted_at is null and public.has_calendar_role(id, 'viewer'));
-- 建立日曆本走 create_calendar()：INSERT ... RETURNING 時 owner 身分還沒由觸發器補上，直接 INSERT 會讀不回來
revoke insert on public.calendars from authenticated, anon;
create policy calendars_update on public.calendars for update to authenticated
  using (public.has_calendar_role(id, 'owner')) with check (public.has_calendar_role(id, 'owner'));

-- calendar_members：自己只能改顯示設定；角色變更走 RPC
create policy members_select on public.calendar_members for select to authenticated
  using (public.has_calendar_role(calendar_id, 'viewer'));
create policy members_update_self on public.calendar_members for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy members_delete on public.calendar_members for delete to authenticated using (
  (user_id = auth.uid() and role <> 'owner')                                   -- 非 owner 自行退出
  or (user_id <> auth.uid() and public.has_calendar_role(calendar_id, 'owner')) -- owner 移除他人
);
revoke insert, update on public.calendar_members from authenticated, anon;
grant update (color, visible) on public.calendar_members to authenticated;

-- 邀請連結：只有 owner
create policy invitations_owner on public.calendar_invitations for all to authenticated
  using (public.has_calendar_role(calendar_id, 'owner'))
  with check (public.has_calendar_role(calendar_id, 'owner'));

-- events：讀 viewer 以上；新增 editor 以上直接 INSERT；修改與刪除只能走 RPC
create policy events_select on public.events for select to authenticated
  using (public.has_calendar_role(calendar_id, 'viewer'));
create policy events_insert on public.events for insert to authenticated
  with check (public.has_calendar_role(calendar_id, 'editor') and created_by = auth.uid());
revoke update, delete on public.events from authenticated, anon;

create policy exceptions_select on public.event_exceptions for select to authenticated
  using (public.has_calendar_role(calendar_id, 'viewer'));
revoke insert, update, delete on public.event_exceptions from authenticated, anon;

create policy changes_select on public.event_changes for select to authenticated
  using (public.has_calendar_role(calendar_id, 'viewer'));
revoke insert, update, delete on public.event_changes from authenticated, anon;

create policy reminders_own on public.event_reminders for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy devices_own on public.devices for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

create policy holidays_read on public.holidays for select to authenticated using (true);
revoke insert, update, delete on public.holidays from authenticated, anon;

-- ───────────────────────── RPC：修改與衝突 ─────────────────────────
-- 同一欄位在 base_version 之後被改過 → conflict；改的是不同欄位 → 自動合併（merged）
create or replace function public.update_event(
  p_event_id     uuid,
  p_base_version integer,
  p_changes      jsonb,
  p_force        boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  allowed constant text[] := array['title','location','notes','start_at','end_at','start_date','end_date','tz','rrule','recurrence_end'];
  v_old    public.events;
  v_new    public.events;
  v_keys   text[];
  v_since  text[];
  v_conf   text[];
  v_last   record;
  v_status text;
begin
  select * into v_old from public.events where id = p_event_id for update;
  if not found or not public.has_calendar_role(v_old.calendar_id, 'editor') then
    raise exception 'event not found or permission denied' using errcode = '42501';
  end if;

  if v_old.deleted_at is not null then
    return jsonb_build_object('status', 'deleted', 'server', to_jsonb(v_old));
  end if;

  select array_agg(k) into v_keys from jsonb_object_keys(p_changes) k;
  if v_keys is null or not v_keys <@ allowed then
    raise exception 'invalid fields: %', array(select unnest(v_keys) except select unnest(allowed)) using errcode = '22023';
  end if;

  v_status := 'ok';
  if v_old.version <> p_base_version then
    select coalesce(array_agg(distinct f), '{}') into v_since
    from public.event_changes c, unnest(c.changed_fields) f
    where c.event_id = p_event_id and c.version > p_base_version;

    select coalesce(array_agg(k), '{}') into v_conf from unnest(v_keys) k where k = any (v_since);

    if cardinality(v_conf) > 0 and not p_force then
      select changed_by, changed_at into v_last
      from public.event_changes where event_id = p_event_id order by version desc limit 1;
      return jsonb_build_object(
        'status', 'conflict',
        'conflict_fields', to_jsonb(v_conf),
        'server', to_jsonb(v_old),
        'last_changed_by', v_last.changed_by,
        'last_changed_at', v_last.changed_at
      );
    end if;
    v_status := case when cardinality(v_conf) > 0 then 'ok' else 'merged' end;  -- 強制覆蓋回報 ok
  end if;

  v_new := jsonb_populate_record(v_old, p_changes);

  update public.events set
    title = v_new.title, location = v_new.location, notes = v_new.notes,
    start_at = v_new.start_at, end_at = v_new.end_at,
    start_date = v_new.start_date, end_date = v_new.end_date,
    tz = v_new.tz, rrule = v_new.rrule, recurrence_end = v_new.recurrence_end,
    version = v_old.version + 1, updated_by = auth.uid()
  where id = p_event_id
  returning * into v_new;

  insert into public.event_changes (event_id, calendar_id, version, changed_fields, before, after, changed_by)
  select p_event_id, v_old.calendar_id, v_new.version, v_keys,
         (select jsonb_object_agg(k, to_jsonb(v_old) -> k) from unnest(v_keys) k),
         (select jsonb_object_agg(k, to_jsonb(v_new) -> k) from unnest(v_keys) k),
         auth.uid();

  return jsonb_build_object('status', v_status, 'server', to_jsonb(v_new));
end;
$$;

-- 軟刪除；別人剛改過就先回 conflict，避免刪掉自己沒看過的內容
create or replace function public.delete_event(p_event_id uuid, p_base_version integer, p_force boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_old public.events;
  v_new public.events;
  v_last record;
begin
  select * into v_old from public.events where id = p_event_id for update;
  if not found or not public.has_calendar_role(v_old.calendar_id, 'editor') then
    raise exception 'event not found or permission denied' using errcode = '42501';
  end if;
  if v_old.deleted_at is not null then
    return jsonb_build_object('status', 'ok', 'server', to_jsonb(v_old));
  end if;
  if v_old.version <> p_base_version and not p_force then
    select changed_by, changed_at into v_last
    from public.event_changes where event_id = p_event_id order by version desc limit 1;
    return jsonb_build_object('status', 'conflict', 'server', to_jsonb(v_old),
                              'last_changed_by', v_last.changed_by, 'last_changed_at', v_last.changed_at);
  end if;

  update public.events set deleted_at = now(), version = v_old.version + 1, updated_by = auth.uid()
  where id = p_event_id returning * into v_new;

  insert into public.event_changes (event_id, calendar_id, version, changed_fields, before, after, changed_by)
  values (p_event_id, v_old.calendar_id, v_new.version, array['deleted_at'],
          jsonb_build_object('deleted_at', null), jsonb_build_object('deleted_at', v_new.deleted_at), auth.uid());

  return jsonb_build_object('status', 'ok', 'server', to_jsonb(v_new));
end;
$$;

create or replace function public.restore_event(p_event_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_old public.events;
  v_new public.events;
begin
  select * into v_old from public.events where id = p_event_id for update;
  if not found or not public.has_calendar_role(v_old.calendar_id, 'editor') then
    raise exception 'event not found or permission denied' using errcode = '42501';
  end if;
  if v_old.deleted_at is null then
    return jsonb_build_object('status', 'ok', 'server', to_jsonb(v_old));
  end if;

  update public.events set deleted_at = null, version = v_old.version + 1, updated_by = auth.uid()
  where id = p_event_id returning * into v_new;

  insert into public.event_changes (event_id, calendar_id, version, changed_fields, before, after, changed_by)
  values (p_event_id, v_old.calendar_id, v_new.version, array['deleted_at'],
          jsonb_build_object('deleted_at', v_old.deleted_at), jsonb_build_object('deleted_at', null), auth.uid());

  return jsonb_build_object('status', 'ok', 'server', to_jsonb(v_new));
end;
$$;

-- 重複行程的單次修改／取消
create or replace function public.upsert_event_exception(
  p_event_id uuid, p_original_start timestamptz,
  p_is_cancelled boolean default false,
  p_title text default null, p_start_at timestamptz default null, p_end_at timestamptz default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_cal uuid;
  v_row public.event_exceptions;
begin
  select calendar_id into v_cal from public.events where id = p_event_id and deleted_at is null and rrule is not null;
  if v_cal is null or not public.has_calendar_role(v_cal, 'editor') then
    raise exception 'recurring event not found or permission denied' using errcode = '42501';
  end if;

  insert into public.event_exceptions (event_id, calendar_id, original_start, is_cancelled, title, start_at, end_at)
  values (p_event_id, v_cal, p_original_start, p_is_cancelled, p_title, p_start_at, p_end_at)
  on conflict (event_id, original_start) do update set
    is_cancelled = excluded.is_cancelled, title = excluded.title,
    start_at = excluded.start_at, end_at = excluded.end_at, deleted_at = null
  returning * into v_row;

  return jsonb_build_object('status', 'ok', 'server', to_jsonb(v_row));
end;
$$;

-- ───────────────────────── RPC：日曆本 ─────────────────────────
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
  insert into public.calendars (name, color, created_by) values (p_name, p_color, auth.uid())
  returning * into v_row;
  return jsonb_build_object('status', 'ok', 'calendar', to_jsonb(v_row));
end;
$$;

-- ───────────────────────── RPC：邀請與同步 ─────────────────────────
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

  insert into public.calendar_members (calendar_id, user_id, role) values (v_inv.calendar_id, auth.uid(), v_inv.role);
  update public.calendar_invitations set use_count = use_count + 1 where id = v_inv.id;

  return jsonb_build_object('status', 'ok', 'calendar_id', v_inv.calendar_id);
end;
$$;

-- 增量同步：回傳 sync_seq > p_since 的資料（含已軟刪除的），App 端以 max_seq 更新 last_seq
create or replace function public.pull_changes(p_calendar_id uuid, p_since bigint default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_result jsonb;
begin
  if not public.has_calendar_role(p_calendar_id, 'viewer') then
    raise exception 'permission denied for calendar %', p_calendar_id using errcode = '42501';
  end if;

  select jsonb_build_object(
    'calendar',   (select to_jsonb(c) from public.calendars c where c.id = p_calendar_id),
    'members',    coalesce((select jsonb_agg(to_jsonb(m)) from public.calendar_members m where m.calendar_id = p_calendar_id and m.sync_seq > p_since), '[]'),
    'events',     coalesce((select jsonb_agg(to_jsonb(e)) from public.events e where e.calendar_id = p_calendar_id and e.sync_seq > p_since), '[]'),
    'exceptions', coalesce((select jsonb_agg(to_jsonb(x)) from public.event_exceptions x where x.calendar_id = p_calendar_id and x.sync_seq > p_since), '[]'),
    'max_seq',    greatest(
                    p_since,
                    coalesce((select max(sync_seq) from public.calendars where id = p_calendar_id), 0),
                    coalesce((select max(sync_seq) from public.calendar_members where calendar_id = p_calendar_id), 0),
                    coalesce((select max(sync_seq) from public.events where calendar_id = p_calendar_id), 0),
                    coalesce((select max(sync_seq) from public.event_exceptions where calendar_id = p_calendar_id), 0)
                  )
  ) into v_result;
  return v_result;
end;
$$;

-- 函式執行權限：只給登入使用者
revoke all on function public.update_event(uuid, integer, jsonb, boolean) from public, anon;
revoke all on function public.delete_event(uuid, integer, boolean) from public, anon;
revoke all on function public.restore_event(uuid) from public, anon;
revoke all on function public.upsert_event_exception(uuid, timestamptz, boolean, text, timestamptz, timestamptz) from public, anon;
revoke all on function public.accept_invitation(text) from public, anon;
revoke all on function public.create_calendar(text, text) from public, anon;
revoke all on function public.pull_changes(uuid, bigint) from public, anon;
revoke all on function public.has_calendar_role(uuid, text) from public, anon;
grant execute on function public.update_event(uuid, integer, jsonb, boolean) to authenticated;
grant execute on function public.delete_event(uuid, integer, boolean) to authenticated;
grant execute on function public.restore_event(uuid) to authenticated;
grant execute on function public.upsert_event_exception(uuid, timestamptz, boolean, text, timestamptz, timestamptz) to authenticated;
grant execute on function public.accept_invitation(text) to authenticated;
grant execute on function public.create_calendar(text, text) to authenticated;
grant execute on function public.pull_changes(uuid, bigint) to authenticated;
grant execute on function public.has_calendar_role(uuid, text) to authenticated;
revoke all on function public.handle_new_user() from public, anon, authenticated;
revoke all on function public.add_calendar_owner() from public, anon, authenticated;

-- ───────────────────────── Realtime ─────────────────────────
-- 前景時訂閱變更通知（Realtime 會套用 RLS，只送有權限的列）
alter publication supabase_realtime add table public.events, public.event_exceptions, public.calendar_members;
