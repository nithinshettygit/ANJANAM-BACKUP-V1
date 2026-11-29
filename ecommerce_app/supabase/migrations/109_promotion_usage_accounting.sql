begin;

-- A promotion use counts once its order is paid, or once an active COD order
-- is placed. Recent online checkouts temporarily reserve a use so concurrent
-- checkouts cannot exceed the limit; failed and expired attempts are excluded.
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
          and
          lower(trim(coalesce(o.payment_method, ''))) = 'razorpay'
          and lower(trim(coalesce(o.payment_status, ''))) = 'pending'
          and lower(trim(coalesce(o.status, ''))) = 'pending_payment'
          and o.created_at >= p_now - interval '30 minutes'
        )
      )
  );
$$;

revoke all on function public.promotion_usage_counts_toward_limit(uuid, timestamptz, boolean)
  from public, anon, authenticated;

create or replace function public.validate_promotion_code(
  p_code text,
  p_user_id uuid,
  p_items jsonb default '[]'::jsonb
)
returns json
language plpgsql
security definer
set search_path = public
as $$
declare
  v_code text := lower(trim(coalesce(p_code, '')));
  v_promo record;
  v_eligible_total numeric := 0;
  v_discount numeric := 0;
  v_commission numeric := 0;
  v_total_usage int;
  v_user_usage int;
  v_item jsonb;
  v_pid uuid;
  v_qty int;
  v_unit_price numeric;
  v_row_count int;
begin
  if v_code = '' then
    return json_build_object('valid', false, 'error', 'Promotion code is required.');
  end if;

  select * into v_promo
  from public.promotions p
  where lower(p.code) = v_code
  limit 1;

  if not found then
    return json_build_object('valid', false, 'error', 'This promotion code is invalid.');
  end if;

  if not v_promo.is_active then
    return json_build_object('valid', false, 'error', 'This promotion is inactive.');
  end if;

  if v_promo.valid_from is not null and now() < v_promo.valid_from then
    return json_build_object('valid', false, 'error', 'This promotion is not active yet.');
  end if;

  if v_promo.valid_until is not null and now() > v_promo.valid_until then
    return json_build_object('valid', false, 'error', 'This promotion has expired.');
  end if;

  select count(*) into v_total_usage
  from public.promotion_usage pu
  where pu.promotion_id = v_promo.id
    and public.promotion_usage_counts_toward_limit(pu.order_id, now());

  if v_promo.usage_limit is not null and v_total_usage >= v_promo.usage_limit then
    return json_build_object('valid', false, 'error', 'Usage limit reached for this promotion.');
  end if;

  if p_user_id is not null then
    select count(*) into v_user_usage
    from public.promotion_usage pu
    where pu.promotion_id = v_promo.id
      and pu.user_id = p_user_id
      and public.promotion_usage_counts_toward_limit(pu.order_id, now());

    if v_promo.per_user_usage_limit is not null and v_user_usage >= v_promo.per_user_usage_limit then
      return json_build_object('valid', false, 'error', 'You have already used this code the maximum number of times.');
    end if;
  end if;

  if jsonb_typeof(p_items) = 'array' then
    for v_row_count in 0 .. jsonb_array_length(p_items)-1 loop
      v_item := p_items->v_row_count;
      if jsonb_typeof(v_item) = 'object' then
        v_pid := nullif((v_item->>'product_id')::uuid, null);
        v_qty := coalesce((v_item->>'quantity')::int, 0);
        v_unit_price := coalesce((v_item->>'unit_price')::numeric, 0);
        if v_pid is not null and v_unit_price >= 0 and v_qty > 0 then
          if array_length(v_promo.applicable_product_ids, 1) is null or v_pid = any(v_promo.applicable_product_ids) then
            v_eligible_total := v_eligible_total + (v_unit_price * v_qty);
          end if;
        end if;
      end if;
    end loop;
  end if;

  if array_length(v_promo.applicable_product_ids, 1) is not null and array_length(v_promo.applicable_product_ids, 1) > 0 and v_eligible_total = 0 then
    return json_build_object('valid', false, 'error', 'This code is not applicable to the products in your cart.');
  end if;

  if v_promo.minimum_order_value > 0 and v_eligible_total < v_promo.minimum_order_value then
    return json_build_object('valid', false, 'error', 'Minimum order value not reached for this promotion.');
  end if;

  if v_promo.discount_type = 'percentage' then
    v_discount := v_eligible_total * (v_promo.discount_value / 100.0);
    if v_promo.maximum_discount is not null and v_discount > v_promo.maximum_discount then
      v_discount := v_promo.maximum_discount;
    end if;
  else
    v_discount := least(v_eligible_total, v_promo.discount_value);
  end if;

  if v_promo.commission_type = 'percentage' then
    v_commission := v_eligible_total * (v_promo.commission_value / 100.0);
  else
    v_commission := least(v_eligible_total, v_promo.commission_value);
  end if;

  return json_build_object(
    'valid', true,
    'promotion_id', v_promo.id,
    'influencer_id', v_promo.influencer_id,
    'eligible_amount_before_discount', v_eligible_total,
    'discount_amount', v_discount,
    'customer_payable_total', v_eligible_total - v_discount,
    'commission_amount', v_commission,
    'discount_type', v_promo.discount_type,
    'discount_value', v_promo.discount_value,
    'commission_type', v_promo.commission_type,
    'commission_value', v_promo.commission_value
  );
end;
$$;

revoke all on function public.validate_promotion_code(text, uuid, jsonb)
  from public, authenticated;

create or replace function public.place_order_checkout_with_promotion(
  p_currency text,
  p_items jsonb,
  p_shipping jsonb,
  p_promotion_code text default null
)
returns table (
  checkout_order_id uuid,
  checkout_user_id uuid,
  checkout_status text,
  checkout_currency text,
  checkout_created_at timestamptz,
  checkout_delivery_fee numeric,
  checkout_subtotal numeric,
  checkout_discount_amount numeric
)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_checkout record;
  v_promo public.promotions%rowtype;
  v_code text := lower(trim(coalesce(p_promotion_code, '')));
  v_eligible_total numeric(12,2) := 0;
  v_discount numeric(12,2) := 0;
  v_commission numeric(12,2) := 0;
  v_total_usage integer;
  v_user_usage integer;
begin
  if auth.uid() is null then
    raise exception 'not_authenticated';
  end if;

  select * into v_checkout
  from public.place_order_checkout(p_currency, p_items, p_shipping);

  if v_checkout.checkout_order_id is null then
    raise exception 'checkout_order_missing';
  end if;

  if v_code <> '' then
    select p.* into v_promo
    from public.promotions p
    where lower(p.code) = v_code
    for update;

    if not found then
      raise exception 'promotion_invalid';
    end if;
    if not v_promo.is_active then
      raise exception 'promotion_inactive';
    end if;
    if v_promo.valid_from is not null and now() < v_promo.valid_from then
      raise exception 'promotion_not_started';
    end if;
    if v_promo.valid_until is not null and now() > v_promo.valid_until then
      raise exception 'promotion_expired';
    end if;
    if v_promo.influencer_id is not null and not exists (
      select 1 from public.influencers i
      where i.id = v_promo.influencer_id and i.status = 'active'
    ) then
      raise exception 'promotion_influencer_inactive';
    end if;

    select count(*) into v_total_usage
    from public.promotion_usage pu
    where pu.promotion_id = v_promo.id
      and public.promotion_usage_counts_toward_limit(pu.order_id, now());
    if v_promo.usage_limit is not null and v_total_usage >= v_promo.usage_limit then
      raise exception 'promotion_usage_limit_reached';
    end if;

    select count(*) into v_user_usage
    from public.promotion_usage pu
    where pu.promotion_id = v_promo.id
      and pu.user_id = auth.uid()
      and public.promotion_usage_counts_toward_limit(pu.order_id, now());
    if v_promo.per_user_usage_limit is not null and v_user_usage >= v_promo.per_user_usage_limit then
      raise exception 'promotion_user_limit_reached';
    end if;

    select coalesce(round(sum(oi.unit_price * oi.quantity), 2), 0)
    into v_eligible_total
    from public.order_items oi
    where oi.order_id = v_checkout.checkout_order_id
      and (coalesce(cardinality(v_promo.applicable_product_ids), 0) = 0
        or oi.product_id = any(v_promo.applicable_product_ids));

    if v_eligible_total <= 0 then
      raise exception 'promotion_products_not_applicable';
    end if;
    if v_promo.minimum_order_value > 0 and v_eligible_total < v_promo.minimum_order_value then
      raise exception 'promotion_minimum_order_not_met';
    end if;

    if v_promo.discount_type = 'percentage' then
      v_discount := round(v_eligible_total * v_promo.discount_value / 100.0, 2);
      if v_promo.maximum_discount is not null then
        v_discount := least(v_discount, v_promo.maximum_discount);
      end if;
    else
      v_discount := least(v_eligible_total, v_promo.discount_value);
    end if;
    v_discount := least(greatest(v_discount, 0), v_eligible_total);

    if v_promo.commission_type = 'percentage' then
      v_commission := round(v_eligible_total * v_promo.commission_value / 100.0, 2);
    else
      v_commission := least(v_eligible_total, v_promo.commission_value);
    end if;

    update public.orders o
    set discount_amount = v_discount
    where o.id = v_checkout.checkout_order_id;

    insert into public.promotion_usage (promotion_id, user_id, order_id)
    values (v_promo.id, auth.uid(), v_checkout.checkout_order_id)
    on conflict (promotion_id, order_id) do nothing;

    insert into public.order_promotion_attribution (
      order_id, promotion_id, coupon_code_snapshot, influencer_id,
      eligible_amount_before_discount, discount_amount,
      commission_type, commission_value, commission_amount,
      applicable_product_ids_snapshot
    ) values (
      v_checkout.checkout_order_id, v_promo.id, v_promo.code, v_promo.influencer_id,
      v_eligible_total, v_discount, v_promo.commission_type,
      v_promo.commission_value, v_commission, v_promo.applicable_product_ids
    )
    on conflict (order_id) do update set
      promotion_id = excluded.promotion_id,
      coupon_code_snapshot = excluded.coupon_code_snapshot,
      influencer_id = excluded.influencer_id,
      eligible_amount_before_discount = excluded.eligible_amount_before_discount,
      discount_amount = excluded.discount_amount,
      commission_type = excluded.commission_type,
      commission_value = excluded.commission_value,
      commission_amount = excluded.commission_amount,
      applicable_product_ids_snapshot = excluded.applicable_product_ids_snapshot;
  end if;

  return query
    select
      v_checkout.checkout_order_id,
      v_checkout.checkout_user_id,
      v_checkout.checkout_status,
      v_checkout.checkout_currency,
      v_checkout.checkout_created_at,
      v_checkout.checkout_delivery_fee,
      v_checkout.checkout_subtotal,
      coalesce((select o.discount_amount from public.orders o where o.id = v_checkout.checkout_order_id), 0);
end;
$$;

revoke all on function public.place_order_checkout_with_promotion(text, jsonb, jsonb, text)
  from public;
grant execute on function public.place_order_checkout_with_promotion(text, jsonb, jsonb, text)
  to authenticated;

create or replace function public.admin_promotion_usage_counts()
returns table (promotion_id uuid, usage_count bigint)
language plpgsql
security definer
set search_path = public
as $$
begin
  if not coalesce(public.is_admin(), false) then
    raise exception 'not_authorized';
  end if;

  return query
    select pu.promotion_id, count(*)
    from public.promotion_usage pu
    where public.promotion_usage_counts_toward_limit(pu.order_id, now(), false)
    group by pu.promotion_id;
end;
$$;

revoke all on function public.admin_promotion_usage_counts() from public, anon;
grant execute on function public.admin_promotion_usage_counts() to authenticated;

commit;
