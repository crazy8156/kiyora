-- 清曆 V1：規格定案後新增的部分。
-- 前提：20261217000000_base.sql（即 clearday_schema.sql）已建立 calendars、calendar_members、holidays 等表。
-- leave_calendar 與用量上限檢查要改到既有 RPC，等合併 base 後再補在下一支 migration。

-- 1. keep-alive 用的 ping()
create or replace function public.ping()
returns jsonb
language sql
security definer
set search_path = public
as $$
  select jsonb_build_object('ok', true, 'at', now(), 'holidays', (select count(*) from public.holidays));
$$;
revoke all on function public.ping() from public;
grant execute on function public.ping() to anon, authenticated;

-- 2. 用量上限（數值放表裡，之後直接改資料就好）
create table if not exists public.app_limits (
  key   text primary key,
  value integer not null check (value > 0),
  note  text
);
insert into public.app_limits (key, value, note) values
  ('calendars_per_owner',      10,    '每人最多擁有幾本日曆本（含私人）'),
  ('members_per_calendar',     10,    '免費版每本成員上限；超過需 Plus'),
  ('active_invites_per_cal',    5,    '每本同時有效的邀請連結'),
  ('invite_max_uses',          10,    '每條邀請連結最多使用次數'),
  ('events_per_calendar',   10000,    '每本行程上限')
on conflict (key) do nothing;
alter table public.app_limits enable row level security;
create policy app_limits_read on public.app_limits for select to authenticated using (true);

create or replace function public.app_limit(p_key text)
returns integer
language sql
stable
security definer
set search_path = public
as $$ select value from public.app_limits where key = p_key $$;

-- 3. 節日包：用 ISO 3166 國碼（TW、JP、US…）或內容代碼（JP_SEASONS、SOLAR_TERMS）。
--    免費：使用者所在國家的假日；其他節日包之後做成付費。V1 只有 TW。
alter table public.holidays add column if not exists pack text not null default 'TW';
create index if not exists holidays_pack_date_idx on public.holidays (pack, date);

-- 4. 付費內容（V1.5 才會寫入，先把表建好）
create table if not exists public.user_entitlements (
  id                   uuid primary key default gen_random_uuid(),
  user_id              uuid not null references auth.users (id) on delete cascade,
  product_id           text not null,                 -- 例：pack_jp、pack_solar_terms、plus_monthly
  store                text not null check (store in ('app_store', 'play', 'web')),
  store_transaction_id text not null,
  status               text not null default 'active' check (status in ('active', 'expired', 'refunded')),
  expires_at           timestamptz,                   -- 買斷為 null；訂閱填到期時間
  created_at           timestamptz not null default now(),
  unique (store, store_transaction_id)
);
create index if not exists user_entitlements_user_idx on public.user_entitlements (user_id) where status = 'active';
alter table public.user_entitlements enable row level security;
create policy user_entitlements_own on public.user_entitlements for select to authenticated
  using (user_id = auth.uid());
-- 寫入只由驗證收據的 Edge Function（service role）執行

-- 每人一列：付費內容額外掛在哪一本（自己不是 owner、但是成員的日曆）
create table if not exists public.user_entitlement_settings (
  user_id            uuid primary key references auth.users (id) on delete cascade,
  pinned_calendar_id uuid references public.calendars (id) on delete set null,
  updated_at         timestamptz not null default now()
);
alter table public.user_entitlement_settings enable row level security;
create policy ues_own_read on public.user_entitlement_settings for select to authenticated
  using (user_id = auth.uid());
-- 寫入走之後的 RPC pin_entitlement_calendar()，在裡面檢查是否為成員
