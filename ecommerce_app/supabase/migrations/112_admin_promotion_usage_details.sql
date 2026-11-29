begin;

create or replace function public.admin_promotion_usage_details(
  p_promotion_id uuid
)
returns table (
  order_id uuid,
  user_id uuid,
  customer_name text,
  customer_email text,
  order_created_at timestamptz,
  order_status text,
  payment_status text,
  payment_method text,
  discount_amount numeric,
  commission_amount numeric,
  payout_eligible boolean
)
language plpgsql
security definer
set search_path = public
as $$
begin
  if not coalesce(public.is_admin(), false) then
    raise exception 'not_authorized';
  end if;

  return query
    select
      o.id,
      o.user_id,
      coalesce(nullif(btrim(p.full_name), ''), 'User'),
      coalesce(nullif(btrim(o.customer_email), ''), nullif(btrim(p.email), '')),
      o.created_at,
      o.status,
      coalesce(o.payment_status, 'pending'),
      coalesce(o.payment_method, ''),
      coalesce(opa.discount_amount, o.discount_amount, 0),
      coalesce(opa.commission_amount, 0),
      lower(trim(coalesce(o.status, ''))) = 'delivered'
        and (
          lower(trim(coalesce(o.payment_status, ''))) = 'paid'
          or lower(trim(coalesce(o.payment_method, ''))) = 'cod'
        )
    from public.promotion_usage pu
    join public.orders o on o.id = pu.order_id
    left join public.profiles p on p.id = pu.user_id
    left join public.order_promotion_attribution opa
      on opa.order_id = pu.order_id
      and opa.promotion_id = pu.promotion_id
    where pu.promotion_id = p_promotion_id
      and public.promotion_usage_counts_toward_limit(
        pu.order_id,
        now(),
        false
      )
    order by o.created_at desc, o.id;
end;
$$;

revoke all on function public.admin_promotion_usage_details(uuid)
  from public, anon;
grant execute on function public.admin_promotion_usage_details(uuid)
  to authenticated;

commit;
