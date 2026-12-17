-- Supabase security advisor：固定 search_path；app_limit 不開放給未登入者
alter function public.touch_sync() set search_path = public;
alter function public.role_rank(text) set search_path = public;
revoke all on function public.app_limit(text) from public, anon;
grant execute on function public.app_limit(text) to authenticated;
