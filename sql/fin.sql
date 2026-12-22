-- FIN agent · Finance: list what is loaded + clear / remove options (HOD only).
-- Additive only: new functions; no existing function or table is changed.

-- What is loaded: P&L months, indirect expense months, sales analysis reports, daily sales by month.
create or replace function public.fin_loaded(p_staff_id integer, p_pin text)
 returns json language plpgsql security definer set search_path to 'public', 'extensions'
as $function$
declare s public.staff;
begin
  s := _auth(p_staff_id, p_pin);
  if s.id is null or s.id = -1 then return _auth_err(s); end if;
  if not s.is_hod then return json_build_object('error','Admin (HOD) only'); end if;
  return json_build_object(
    'pl', (select coalesce(json_agg(json_build_object('month', m.month, 'sales', m.sales, 'purchases', m.purchases,
            'updated_by', m.updated_by, 'updated_at', m.updated_at) order by m.month desc), '[]') from fin_months m),
    'expenses', (select coalesce(json_agg(x order by x.month desc), '[]') from (
        select mm.month,
          (select count(*) from exp_entries e where e.month = mm.month) as heads,
          (select sum(e.budget) from exp_entries e where e.month = mm.month) as budget,
          (select sum(e.actual) from exp_entries e where e.month = mm.month) as actual,
          (select count(*) from exp_ledgers l where l.month = mm.month) as ledgers
        from (select month from exp_entries union select month from exp_ledgers) mm) x),
    'salesrep', (select coalesce(json_agg(x order by x.period_from desc, x.group_by), '[]') from (
        select r.group_by, coalesce(r.branch,'') as branch, r.period_from, r.period_to, count(*) as rows, sum(r.sales) as sales,
               max(r.imported_at) as imported_at, max(r.imported_by) as imported_by
        from sales_rep r group by r.group_by, coalesce(r.branch,''), r.period_from, r.period_to) x),
    'sales', (select coalesce(json_agg(x order by x.month desc), '[]') from (
        select date_trunc('month', l.sale_date)::date as month, min(l.sale_date) as first, max(l.sale_date) as last,
               count(distinct l.sale_date) as days, count(*) as rows, sum(l.sales) as sales
        from sales_lines l group by 1) x)
  );
end $function$;

-- Clear one month: p_what = 'pl' (the P&L figures of that month) or 'expenses' (budget/actual lines and Tally ledger detail of that month).
create or replace function public.fin_clear_month(p_staff_id integer, p_pin text, p_month date, p_what text)
 returns json language plpgsql security definer set search_path to 'public', 'extensions'
as $function$
declare s public.staff; m date := date_trunc('month', p_month)::date; n1 int := 0; n2 int := 0;
begin
  s := _auth(p_staff_id, p_pin);
  if s.id is null or s.id = -1 then return _auth_err(s); end if;
  if not s.is_hod then return json_build_object('error','Admin (HOD) only'); end if;
  if p_month is null then return json_build_object('error','Pick a month'); end if;
  if p_what = 'pl' then
    delete from fin_months where month = m; get diagnostics n1 = row_count;
    return json_build_object('ok', true, 'rows', n1);
  elsif p_what = 'expenses' then
    delete from exp_entries where month = m; get diagnostics n1 = row_count;
    delete from exp_ledgers where month = m; get diagnostics n2 = row_count;
    return json_build_object('ok', true, 'lines', n1, 'ledgers', n2);
  end if;
  return json_build_object('error','Unknown item to clear');
end $function$;

-- Remove one imported Sales Analysis report (one group-by + branch + period).
create or replace function public.fin_delete_salesrep(p_staff_id integer, p_pin text, p_group text, p_branch text, p_from date, p_to date)
 returns json language plpgsql security definer set search_path to 'public', 'extensions'
as $function$
declare s public.staff; n int;
begin
  s := _auth(p_staff_id, p_pin);
  if s.id is null or s.id = -1 then return _auth_err(s); end if;
  if not s.is_hod then return json_build_object('error','Admin (HOD) only'); end if;
  if p_from is null or p_to is null or coalesce(trim(p_group),'') = '' then return json_build_object('error','Pick a report'); end if;
  delete from sales_rep where group_by = lower(trim(p_group)) and period_from = p_from and period_to = p_to
    and (p_branch is null or coalesce(branch,'') = p_branch);
  get diagnostics n = row_count;
  return json_build_object('ok', true, 'rows', n);
end $function$;
