begin;

-- A completed refund releases the promotion use for both customer and admin
-- counts, regardless of the order's fulfillment status.
create or replace function public.promotion_usage_counts_toward_limit(
  p_order_id uuid,
  p_now timestamptz default now(),
  p_include_reservations boolean default true
)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.orders o
    where o.id = p_order_id
      and lower(trim(coalesce(o.refund_status, ''))) not in (
        'refunded', 'refund_completed'
      )
      and lower(trim(coalesce(o.payment_status, ''))) <> 'refunded'
      and lower(trim(coalesce(o.status, ''))) not in (
        'refunded', 'refund_completed'
      )
      and (
        (
          lower(trim(coalesce(o.payment_status, ''))) = 'paid'
          and lower(trim(coalesce(o.status, ''))) not in (
            'cancelled', 'canceled', 'payment_failed',
            'payment_failed_inventory', 'out_of_stock_after_payment'
          )
        )
        or (
          lower(trim(coalesce(o.payment_method, ''))) = 'cod'
          and lower(trim(coalesce(o.status, ''))) not in (
            'cancelled', 'canceled', 'payment_failed',
            'payment_failed_inventory', 'out_of_stock_after_payment'
          )
        )
        or (
          p_include_reservations
          and lower(trim(coalesce(o.payment_method, ''))) = 'razorpay'
          and lower(trim(coalesce(o.payment_status, ''))) = 'pending'
          and lower(trim(coalesce(o.status, ''))) = 'pending_payment'
          and o.created_at >= p_now - interval '30 minutes'
        )
      )
  );
$$;

-- Disable and normalize legacy rules that violate the admin business rules
-- before adding validated constraints.
update public.promotions
set is_active = false,
    discount_value = case
      when discount_type = 'percentage' then least(discount_value, 100)
      else discount_value
    end,
    commission_value = case
      when commission_type = 'percentage' then least(commission_value, 100)
      else commission_value
    end,
    maximum_discount = case
      when maximum_discount < 0 then null
      else maximum_discount
    end,
    usage_limit = case when usage_limit <= 0 then null else usage_limit end,
    per_user_usage_limit = case
      when per_user_usage_limit <= 0 then null
      else per_user_usage_limit
    end
where (discount_type = 'percentage' and discount_value > 100)
   or (commission_type = 'percentage' and commission_value > 100)
   or maximum_discount < 0
   or usage_limit <= 0
   or per_user_usage_limit <= 0;

alter table public.promotions
  add constraint promotions_discount_percentage_range
    check (
      discount_type <> 'percentage'
      or discount_value between 0 and 100
    ),
  add constraint promotions_commission_percentage_range
    check (
      commission_type <> 'percentage'
      or commission_value between 0 and 100
    ),
  add constraint promotions_maximum_discount_nonnegative
    check (maximum_discount is null or maximum_discount >= 0),
  add constraint promotions_usage_limit_positive
    check (usage_limit is null or usage_limit > 0),
  add constraint promotions_per_user_usage_limit_positive
    check (per_user_usage_limit is null or per_user_usage_limit > 0);

do $$
declare
  v_duplicate_codes text;
begin
  select string_agg(duplicate.code_key, ', ')
  into v_duplicate_codes
  from (
    select lower(trim(code)) as code_key
    from public.promotions
    where trim(code) <> ''
    group by lower(trim(code))
    having count(*) > 1
    order by lower(trim(code))
    limit 10
  ) as duplicate;

  if v_duplicate_codes is not null then
    raise exception
      'promotion_codes_not_case_insensitively_unique: %; resolve these codes before applying this migration',
      v_duplicate_codes;
  end if;
end;
$$;

create unique index promotions_code_case_insensitive_unique
  on public.promotions (lower(trim(code)))
  where trim(code) <> '';

commit;
