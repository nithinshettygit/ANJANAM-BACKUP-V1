begin;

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
  v_vid uuid;
  v_qty int;
  v_unit_price numeric;
  v_product_active boolean;
  v_has_variants boolean;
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

  if v_promo.influencer_id is not null and not exists (
    select 1
    from public.influencers i
    where i.id = v_promo.influencer_id
      and i.status = 'active'
  ) then
    return json_build_object('valid', false, 'error', 'This promotion is no longer active.');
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

    if v_promo.per_user_usage_limit is not null
       and v_user_usage >= v_promo.per_user_usage_limit then
      return json_build_object('valid', false, 'error', 'You have already used this code the maximum number of times.');
    end if;
  end if;

  if jsonb_typeof(p_items) = 'array' and jsonb_array_length(p_items) > 0 then
    for v_row_count in 0 .. jsonb_array_length(p_items) - 1 loop
      v_item := p_items->v_row_count;
      if jsonb_typeof(v_item) <> 'object' then
        return json_build_object('valid', false, 'error', 'A product in your cart is invalid.');
      end if;

      begin
        v_pid := (v_item->>'product_id')::uuid;
        v_vid := nullif(trim(v_item->>'variant_id'), '')::uuid;
        v_qty := (v_item->>'quantity')::int;
      exception
        when invalid_text_representation then
          return json_build_object('valid', false, 'error', 'A product or option in your cart is invalid.');
      end;

      if v_pid is null or v_qty is null or v_qty < 1 then
        return json_build_object('valid', false, 'error', 'A product or quantity in your cart is invalid.');
      end if;

      select
        p.is_active,
        exists (
          select 1 from public.product_variants pv
          where pv.product_id = p.id
        )
      into v_product_active, v_has_variants
      from public.products p
      where p.id = v_pid;

      if not found or not coalesce(v_product_active, false) then
        return json_build_object('valid', false, 'error', 'A product in your cart is no longer available.');
      end if;

      if v_has_variants then
        if v_vid is null then
          return json_build_object('valid', false, 'error', 'Please select a product option for each item.');
        end if;

        select pv.price into v_unit_price
        from public.product_variants pv
        where pv.id = v_vid and pv.product_id = v_pid;

        if not found then
          return json_build_object('valid', false, 'error', 'A selected product option is no longer available.');
        end if;
      else
        if v_vid is not null then
          return json_build_object('valid', false, 'error', 'A selected option does not belong to this product.');
        end if;

        select p.price into v_unit_price
        from public.products p
        where p.id = v_pid;
      end if;

      if array_length(v_promo.applicable_product_ids, 1) is null
         or v_pid = any(v_promo.applicable_product_ids) then
        v_eligible_total := v_eligible_total + (v_unit_price * v_qty);
      end if;
    end loop;
  end if;

  v_eligible_total := round(v_eligible_total, 2);

  if v_eligible_total <= 0 then
    return json_build_object('valid', false, 'error', 'This code is not applicable to the products in your cart.');
  end if;

  if v_promo.minimum_order_value > 0
     and v_eligible_total < v_promo.minimum_order_value then
    return json_build_object('valid', false, 'error', 'Minimum order value not reached for this promotion.');
  end if;

  if v_promo.discount_type = 'percentage' then
    v_discount := round(v_eligible_total * (v_promo.discount_value / 100.0), 2);
    if v_promo.maximum_discount is not null then
      v_discount := least(v_discount, v_promo.maximum_discount);
    end if;
  else
    v_discount := least(v_eligible_total, v_promo.discount_value);
  end if;
  v_discount := least(greatest(v_discount, 0), v_eligible_total);

  if v_promo.commission_type = 'percentage' then
    v_commission := round(v_eligible_total * (v_promo.commission_value / 100.0), 2);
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

commit;
