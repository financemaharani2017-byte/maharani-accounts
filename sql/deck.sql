-- DECK agent: team-wide app settings (used for the HOD meeting presentation template).
-- Additive only. Safe to run more than once.

create table if not exists public.app_settings(
  key        text primary key,
  value      jsonb,
  updated_at timestamptz default now(),
  updated_by text
);
alter table public.app_settings enable row level security;   -- only reachable through the RPCs below
revoke all on public.app_settings from anon, authenticated;

-- Read a setting: any signed-in staff member.
create or replace function public.app_setting_get(p_staff_id integer, p_pin text, p_key text)
 returns json
 language plpgsql
 security definer
 set search_path to 'public', 'extensions'
as $function$
declare s public.staff; r public.app_settings;
begin
  s := _auth(p_staff_id, p_pin);
  if s.id is null or s.id = -1 then return _auth_err(s); end if;
  select * into r from app_settings where key = p_key;
  return json_build_object('key', p_key, 'value', r.value, 'updated_at', r.updated_at, 'updated_by', r.updated_by);
end $function$;

-- Save a setting: HOD only.
create or replace function public.app_setting_set(p_staff_id integer, p_pin text, p_key text, p_value jsonb)
 returns json
 language plpgsql
 security definer
 set search_path to 'public', 'extensions'
as $function$
declare s public.staff;
begin
  s := _auth(p_staff_id, p_pin);
  if s.id is null or s.id = -1 then return _auth_err(s); end if;
  if not s.is_hod then return json_build_object('error','Only the HOD can change this setting'); end if;
  if coalesce(trim(p_key),'') = '' then return json_build_object('error','Setting name is empty'); end if;
  insert into app_settings(key, value, updated_at, updated_by) values (p_key, p_value, now(), s.name)
    on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = excluded.updated_by;
  return json_build_object('ok', true, 'key', p_key, 'value', p_value, 'updated_by', s.name);
end $function$;

grant execute on function public.app_setting_get(integer, text, text) to anon, authenticated;
grant execute on function public.app_setting_set(integer, text, text, jsonb) to anon, authenticated;
