-- DASH agent (22 Dec 2026): get_board adds per-KPI routine-duty progress.
-- Backward compatible: only adds the fields duty_total, duty_done, duty_na to each kpis[] item.
-- duty_total = active duties linked to the KPI (freq not 'As needed'), minus those marked Not applicable in their current period
-- duty_done  = of those, ticked Done for the current period (_duty_period(freq, board date))
-- The app shows KPI % = duty_done / duty_total when duty_total > 0, otherwise the manual % entered on the KPI.

CREATE OR REPLACE FUNCTION public.get_board(p_staff_id integer, p_pin text, p_date date DEFAULT NULL::date)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare s public.staff; d date := coalesce(p_date, (now() at time zone 'Asia/Kolkata')::date);
begin
  s := _auth(p_staff_id, p_pin);
  if s.id is null or s.id = -1 then return _auth_err(s); end if;
  return json_build_object(
    'date', d,
    'kpis', (select coalesce(json_agg(json_build_object('id',k.id,'kra_no',k.kra_no,'kra',k.kra,'kpi',k.kpi,
              'frequency',k.frequency,'assignees',k.assignees,'status',k.status,'pct',k.pct,'target_date',k.target_date,
              'note',k.note,'updated_at',k.updated_at,'updated_by',k.updated_by,'weight',k.weight,
              'target',k.target,'measured_by',k.measured_by,'own',coalesce(w.own_work,false),'okr',w.okr_id,
              'duty_total',coalesce(dc.total,0),'duty_done',coalesce(dc.done,0),'duty_na',coalesce(dc.na,0)) order by k.sort), '[]')
              from kpis k left join kra_weights w on w.kra_no = k.kra_no
              left join lateral (
                -- routine duties linked to this KPI, for the current period of each duty (As needed duties are not counted)
                select count(*) filter (where coalesce(l.status,'') <> 'Not applicable') as total,
                       count(*) filter (where l.status = 'Done') as done,
                       count(*) filter (where l.status = 'Not applicable') as na
                from duties x left join duty_log l on l.duty_id = x.id and l.period = _duty_period(x.freq, d)
                where x.active and x.kpi_id = k.id and x.freq <> 'As needed') dc on true),
    'kra_weights', (select coalesce(json_object_agg(w.kra_no, w.weight), '{}'::json) from kra_weights w),
    'kras', (select coalesce(json_agg(json_build_object('no',w.kra_no,'name',w.name,'okr',w.okr_id,'weight',w.weight,'own',w.own_work) order by w.kra_no), '[]') from kra_weights w),
    'okrs', (select coalesce(json_agg(json_build_object('id',o.id,'title',o.title,'krs',o.key_results) order by o.sort), '[]') from okrs o),
    'staff', (select coalesce(json_agg(json_build_object('id', x.id, 'name', x.name, 'role', x.role, 'designation', x.designation,
                 'responsibilities', x.responsibilities, 'is_hod', x.is_hod) order by x.sort), '[]')
              from staff x where x.active),
    'updates', (select coalesce(json_agg(json_build_object('id', u.id, 'staff_id', u.staff_id, 'staff', st.name,
                 'kpi_id', u.kpi_id, 'status', u.status, 'pct', u.pct, 'note', u.note,
                 'created_at', u.created_at) order by u.created_at desc), '[]')
                from updates u join staff st on st.id = u.staff_id
                where u.work_date = d and (s.is_hod or u.staff_id = s.id)),
    'submissions', case when s.is_hod then (select coalesce(json_agg(json_build_object('token', b.token,
                 'as_of', b.as_of, 'submitted_at', b.submitted_at, 'submitted_by', b.submitted_by)
                 order by b.submitted_at desc), '[]') from (select * from submissions order by submitted_at desc limit 20) b)
                 else '[]'::json end
  );
end $function$
;
;

-- DASH agent: new admin RPCs for the Admin > KPI editor (all HOD only, all additive).
-- KPI target and "measured by" text
CREATE OR REPLACE FUNCTION public.hod_save_kpi_meta(p_staff_id integer, p_pin text, p_id text, p_target text, p_measured_by text, p_weight numeric DEFAULT NULL)
 RETURNS json LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'extensions'
AS $function$
declare s public.staff;
begin
  s := _auth(p_staff_id, p_pin);
  if s.id is null or s.id = -1 then return _auth_err(s); end if;
  if not s.is_hod then return json_build_object('error','Admin (HOD) only'); end if;
  if p_weight is not null and (p_weight < 0 or p_weight > 100) then return json_build_object('error','Weight must be 0 to 100'); end if;
  update kpis set target = nullif(trim(p_target),''), measured_by = nullif(trim(p_measured_by),''),
    weight = coalesce(p_weight, weight) where id = p_id;
  if not found then return json_build_object('error','KPI not found'); end if;
  return json_build_object('ok', true);
end $function$;

-- KRA name, OKR link and "managers' own work" flag (weight is kept; weights are saved by hod_save_weights)
CREATE OR REPLACE FUNCTION public.hod_save_kra(p_staff_id integer, p_pin text, p_kra_no integer, p_name text, p_okr_id text, p_own_work boolean DEFAULT false)
 RETURNS json LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'extensions'
AS $function$
declare s public.staff;
begin
  s := _auth(p_staff_id, p_pin);
  if s.id is null or s.id = -1 then return _auth_err(s); end if;
  if not s.is_hod then return json_build_object('error','Admin (HOD) only'); end if;
  if p_kra_no is null or p_kra_no < 1 or coalesce(trim(p_name),'') = '' then return json_build_object('error','KRA number and name are required'); end if;
  if nullif(trim(p_okr_id),'') is not null and not exists(select 1 from okrs where id = trim(p_okr_id)) then return json_build_object('error','Unknown OKR'); end if;
  insert into kra_weights(kra_no, weight, name, okr_id, own_work) values (p_kra_no, 0, trim(p_name), nullif(trim(p_okr_id),''), coalesce(p_own_work,false))
  on conflict (kra_no) do update set name = excluded.name, okr_id = excluded.okr_id, own_work = excluded.own_work;
  update kpis set kra = trim(p_name) where kra_no = p_kra_no;
  return json_build_object('ok', true);
end $function$;

-- OKR title and key results (p_krs = json array of text)
CREATE OR REPLACE FUNCTION public.hod_save_okr(p_staff_id integer, p_pin text, p_id text, p_title text, p_krs jsonb)
 RETURNS json LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'extensions'
AS $function$
declare s public.staff;
begin
  s := _auth(p_staff_id, p_pin);
  if s.id is null or s.id = -1 then return _auth_err(s); end if;
  if not s.is_hod then return json_build_object('error','Admin (HOD) only'); end if;
  if coalesce(trim(p_id),'') = '' or coalesce(trim(p_title),'') = '' then return json_build_object('error','OKR id and title are required'); end if;
  if p_krs is null or jsonb_typeof(p_krs) <> 'array' then return json_build_object('error','Key results must be a list'); end if;
  insert into okrs(id, title, key_results, sort) values (trim(p_id), trim(p_title), p_krs,
      coalesce((select max(sort)+1 from okrs), 1))
  on conflict (id) do update set title = excluded.title, key_results = excluded.key_results;
  return json_build_object('ok', true);
end $function$;
