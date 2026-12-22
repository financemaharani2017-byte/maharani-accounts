-- SHELL agent: employee photo + per-user theme (additive only)
alter table staff add column if not exists photo text, add column if not exists theme text;

-- Set or clear (p_photo null/'') a staff photo. Self, or any staff if HOD.
create or replace function public.staff_set_photo(p_staff_id int, p_pin text, p_target int, p_photo text)
returns json language plpgsql security definer set search_path to 'public','extensions' as $$
declare s public.staff;
begin
  s := _auth(p_staff_id, p_pin);
  if s.id is null or s.id = -1 then return _auth_err(s); end if;
  if p_target is distinct from s.id and not s.is_hod then return json_build_object('error','You can change only your own photo'); end if;
  if p_photo is not null and p_photo <> '' and (p_photo !~ '^data:image/(jpeg|png|webp);base64,' or length(p_photo) > 400000) then
    return json_build_object('error','Photo is not valid or too big'); end if;
  update staff set photo = nullif(p_photo,'') where id = p_target;
  if not found then return json_build_object('error','Staff not found'); end if;
  return json_build_object('ok', true);
end $$;

-- {"<id>": "<data url>"} for active staff that have a photo
create or replace function public.staff_photos(p_staff_id int, p_pin text)
returns json language plpgsql security definer set search_path to 'public','extensions' as $$
declare s public.staff;
begin
  s := _auth(p_staff_id, p_pin);
  if s.id is null or s.id = -1 then return _auth_err(s); end if;
  return (select coalesce(json_object_agg(id::text, photo), '{}'::json) from staff where active and photo is not null);
end $$;

-- Save my own colour theme
create or replace function public.staff_set_theme(p_staff_id int, p_pin text, p_theme text)
returns json language plpgsql security definer set search_path to 'public','extensions' as $$
declare s public.staff;
begin
  s := _auth(p_staff_id, p_pin);
  if s.id is null or s.id = -1 then return _auth_err(s); end if;
  if p_theme is not null and p_theme !~ '^[a-z0-9-]{1,30}$' then return json_build_object('error','Bad theme'); end if;
  update staff set theme = nullif(p_theme,'') where id = s.id;
  return json_build_object('ok', true);
end $$;

-- My profile for the profile card
create or replace function public.my_profile(p_staff_id int, p_pin text)
returns json language plpgsql security definer set search_path to 'public','extensions' as $$
declare s public.staff;
begin
  s := _auth(p_staff_id, p_pin);
  if s.id is null or s.id = -1 then return _auth_err(s); end if;
  return json_build_object('id', s.id, 'name', s.name, 'designation', s.designation, 'role', s.role,
    'is_hod', s.is_hod, 'photo', s.photo, 'theme', s.theme);
end $$;

-- (Supabase grants EXECUTE to anon by default, like the other RPCs)
