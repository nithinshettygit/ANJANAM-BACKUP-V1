alter table public.orders
  add column if not exists discount_amount numeric(12,2) not null default 0
  check (discount_amount >= 0);
alter table public.order_promotion_attribution
  add column if not exists applicable_product_ids_snapshot uuid[] not null default '{}';

alter table public.influencers enable row level security;
alter table public.promotions enable row level security;
alter table public.promotion_usage enable row level security;
alter table public.order_promotion_attribution enable row level security;

revoke all on public.influencers, public.promotions,
  public.promotion_usage, public.order_promotion_attribution from anon;
revoke all on public.influencers, public.promotions,
  public.promotion_usage, public.order_promotion_attribution from authenticated;

grant select, insert, update, delete on public.influencers, public.promotions to authenticated;
grant select on public.promotion_usage, public.order_promotion_attribution to authenticated;

drop policy if exists influencers_admin_all on public.influencers;
create policy influencers_admin_all on public.influencers
for all to authenticated using (public.is_admin()) with check (public.is_admin());

drop policy if exists promotions_admin_all on public.promotions;
create policy promotions_admin_all on public.promotions
for all to authenticated using (public.is_admin()) with check (public.is_admin());

drop policy if exists promotion_usage_admin_select on public.promotion_usage;
create policy promotion_usage_admin_select on public.promotion_usage
for select to authenticated using (public.is_admin());

drop policy if exists order_promotion_attribution_admin_select on public.order_promotion_attribution;
create policy order_promotion_attribution_admin_select on public.order_promotion_attribution
for select to authenticated using (public.is_admin());

create or replace function public.preview_promotion_code(
  p_code text,
  p_items jsonb default '[]'::jsonb
)
returns json
language plpgsql
security definer
set search_path = public
as $$
declare
  v_result jsonb;
begin
  if auth.uid() is null then
    return json_build_object('valid', false, 'error', 'Sign in to use a promotion code.');
  end if;
  v_result := public.validate_promotion_code(p_code, auth.uid(), p_items)::jsonb;
  if v_result->>'valid' = 'true' then
    v_result := v_result || jsonb_build_object(
      'discount_amount', least(
        greatest(coalesce((v_result->>'discount_amount')::numeric, 0), 0),
        coalesce((v_result->>'eligible_amount_before_discount')::numeric, 0)
      ),
      'customer_payable_total', greatest(
        coalesce((v_result->>'eligible_amount_before_discount')::numeric, 0)
        - coalesce((v_result->>'discount_amount')::numeric, 0),
        0
      )
    );
  end if;
  return (v_result - 'commission_amount' - 'commission_type' - 'commission_value')::json;
end;
$$;

revoke all on function public.validate_promotion_code(text, uuid, jsonb) from public, authenticated;
revoke all on function public.preview_promotion_code(text, jsonb) from public;
grant execute on function public.preview_promotion_code(text, jsonb) to authenticated;
revoke all on function public.record_order_promotion_snapshot(uuid, uuid, text, uuid, numeric, numeric, text, numeric, numeric) from public, authenticated;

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

    if not found then raise exception 'promotion_invalid'; end if;
    if not v_promo.is_active then raise exception 'promotion_inactive'; end if;
    if v_promo.valid_from is not null and now() < v_promo.valid_from then raise exception 'promotion_not_started'; end if;
    if v_promo.valid_until is not null and now() > v_promo.valid_until then raise exception 'promotion_expired'; end if;
    if v_promo.influencer_id is not null and not exists (
      select 1 from public.influencers i
      where i.id = v_promo.influencer_id and i.status = 'active'
    ) then raise exception 'promotion_influencer_inactive'; end if;

    select count(*) into v_total_usage from public.promotion_usage pu where pu.promotion_id = v_promo.id;
    if v_promo.usage_limit is not null and v_total_usage >= v_promo.usage_limit then
      raise exception 'promotion_usage_limit_reached';
    end if;
    select count(*) into v_user_usage
    from public.promotion_usage pu
    where pu.promotion_id = v_promo.id and pu.user_id = auth.uid();
    if v_promo.per_user_usage_limit is not null and v_user_usage >= v_promo.per_user_usage_limit then
      raise exception 'promotion_user_limit_reached';
    end if;

    select coalesce(round(sum(oi.unit_price * oi.quantity), 2), 0)
    into v_eligible_total
    from public.order_items oi
    where oi.order_id = v_checkout.checkout_order_id
      and (coalesce(cardinality(v_promo.applicable_product_ids), 0) = 0
        or oi.product_id = any(v_promo.applicable_product_ids));

    if v_eligible_total <= 0 then raise exception 'promotion_products_not_applicable'; end if;
    if v_promo.minimum_order_value > 0 and v_eligible_total < v_promo.minimum_order_value then
      raise exception 'promotion_minimum_order_not_met';
    end if;

    if v_promo.discount_type = 'percentage' then
      v_discount := round(v_eligible_total * v_promo.discount_value / 100.0, 2);
      if v_promo.maximum_discount is not null then v_discount := least(v_discount, v_promo.maximum_discount); end if;
    else
      v_discount := least(v_eligible_total, v_promo.discount_value);
    end if;
    v_discount := least(greatest(v_discount, 0), v_eligible_total);
    if v_promo.commission_type = 'percentage' then
      v_commission := round(v_eligible_total * v_promo.commission_value / 100.0, 2);
    else
      v_commission := least(v_eligible_total, v_promo.commission_value);
    end if;

    update public.orders o set discount_amount = v_discount where o.id = v_checkout.checkout_order_id;
    insert into public.promotion_usage (promotion_id, user_id, order_id)
    values (v_promo.id, auth.uid(), v_checkout.checkout_order_id);
    insert into public.order_promotion_attribution (
      order_id, promotion_id, coupon_code_snapshot, influencer_id,
      eligible_amount_before_discount, discount_amount,
      commission_type, commission_value, commission_amount,
      applicable_product_ids_snapshot
    ) values (
      v_checkout.checkout_order_id, v_promo.id, v_promo.code, v_promo.influencer_id,
      v_eligible_total, v_discount, v_promo.commission_type,
      v_promo.commission_value, v_commission, v_promo.applicable_product_ids
    );
  end if;

  return query select
    v_checkout.checkout_order_id, v_checkout.checkout_user_id,
    v_checkout.checkout_status, v_checkout.checkout_currency,
    v_checkout.checkout_created_at, v_checkout.checkout_delivery_fee,
    v_checkout.checkout_subtotal,
    coalesce((select o.discount_amount from public.orders o where o.id = v_checkout.checkout_order_id), 0);
end;
$$;

revoke all on function public.place_order_checkout_with_promotion(text, jsonb, jsonb, text) from public;
grant execute on function public.place_order_checkout_with_promotion(text, jsonb, jsonb, text) to authenticated;

create or replace function public.order_item_discount_amount(p_order_item_id uuid)
returns numeric
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((
    select round(opa.discount_amount * (oi.unit_price * oi.quantity)
      / nullif(opa.eligible_amount_before_discount, 0), 2)
    from public.order_items oi
    join public.order_promotion_attribution opa on opa.order_id = oi.order_id
    where oi.id = p_order_item_id
      and (coalesce(cardinality(opa.applicable_product_ids_snapshot), 0) = 0
        or oi.product_id = any(opa.applicable_product_ids_snapshot))
  ), 0);
$$;

revoke all on function public.order_item_discount_amount(uuid) from public;

create or replace function public.maybe_initiate_order_cancellation_refund(p_order_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.orders%rowtype;
  v_subtotal numeric(12,2);
  v_total numeric(12,2);
begin
  select * into v_order from public.orders where id = p_order_id;
  if not found or lower(trim(v_order.status)) <> 'cancelled'
     or lower(trim(coalesce(v_order.payment_status, ''))) <> 'paid'
     or lower(trim(coalesce(v_order.payment_method, ''))) <> 'razorpay' then return; end if;
  if exists (select 1 from public.refunds rf where rf.order_id = p_order_id and rf.refund_source = 'order_cancellation') then return; end if;
  if v_order.razorpay_payment_id is null or length(trim(v_order.razorpay_payment_id::text)) < 1 then
    raise exception 'order_cancellation_refund_missing_payment_reference';
  end if;
  select coalesce(round(sum(oi.unit_price * oi.quantity), 2), 0)
  into v_subtotal from public.order_items oi where oi.order_id = p_order_id;
  v_total := greatest(0, round(v_subtotal - coalesce(v_order.discount_amount, 0) + coalesce(v_order.delivery_fee, 0), 2));
  if v_total <= 0 then raise exception 'order_cancellation_refund_invalid_amount'; end if;
  insert into public.refunds (
    order_id, return_id, user_id, refund_amount, refund_method,
    refund_status, payment_transaction_id, refund_source
  ) values (
    p_order_id, null, v_order.user_id, v_total, 'original_payment',
    'refund_initiated', trim(v_order.razorpay_payment_id::text), 'order_cancellation'
  );
end;
$$;

create or replace function public.refunds_before_write_guard()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_return_status text;
  v_line_total numeric(12,2);
  v_order_total numeric(12,2);
  v_subtotal numeric(12,2);
  v_o public.orders%rowtype;
  v_src text;
begin
  v_src := lower(trim(coalesce(new.refund_source, 'return')));
  if tg_op = 'INSERT' and v_src = 'order_cancellation' then
    select * into v_o from public.orders where id = new.order_id;
    if not found then raise exception 'order_not_found'; end if;
    if lower(trim(v_o.status)) <> 'cancelled' then raise exception 'order_cancellation_refund_order_not_cancelled'; end if;
    if lower(trim(coalesce(v_o.payment_status, ''))) <> 'paid' then raise exception 'order_cancellation_refund_order_not_paid'; end if;
    if new.refund_method is null or length(trim(new.refund_method::text)) < 1 then raise exception 'refund_method_required'; end if;
    if new.refund_method = 'original_payment' and (new.payment_transaction_id is null or length(trim(new.payment_transaction_id::text)) < 1) then
      raise exception 'refund_checklist_payment_reference_required';
    end if;
    select coalesce(round(sum(oi.unit_price * oi.quantity), 2), 0) into v_subtotal
    from public.order_items oi where oi.order_id = new.order_id;
    v_order_total := greatest(0, round(v_subtotal - coalesce(v_o.discount_amount, 0) + coalesce(v_o.delivery_fee, 0), 2));
    if new.refund_amount > v_order_total then raise exception 'refund_exceeds_order_total'; end if;
    return new;
  end if;
  if tg_op = 'INSERT' then
    if new.return_id is null then raise exception 'return_id_required_for_return_refund'; end if;
    select r.return_status into v_return_status from public.returns r where r.id = new.return_id;
    if v_return_status is null then raise exception 'return_not_found'; end if;
    if lower(trim(v_return_status)) not in ('returned') then raise exception 'return_not_ready_for_refund'; end if;
    if new.refund_method is null or length(trim(new.refund_method::text)) < 1 then raise exception 'refund_method_required'; end if;
    if new.refund_method = 'original_payment' and (new.payment_transaction_id is null or length(trim(new.payment_transaction_id::text)) < 1) then
      raise exception 'refund_checklist_payment_reference_required';
    end if;
  end if;
  if tg_op = 'INSERT' or (tg_op = 'UPDATE' and new.refund_amount is distinct from old.refund_amount) then
    if lower(trim(coalesce(new.refund_source, 'return'))) = 'order_cancellation' then
      select * into v_o from public.orders where id = new.order_id;
      select coalesce(round(sum(oi.unit_price * oi.quantity), 2), 0) into v_subtotal
      from public.order_items oi where oi.order_id = new.order_id;
      v_order_total := greatest(0, round(v_subtotal - coalesce(v_o.discount_amount, 0) + coalesce(v_o.delivery_fee, 0), 2));
      if new.refund_amount > v_order_total then raise exception 'refund_exceeds_order_total'; end if;
    else
      select round((oi.unit_price * oi.quantity - public.order_item_discount_amount(oi.id))::numeric, 2)
      into v_line_total
      from public.returns r inner join public.order_items oi on oi.id = r.order_item_id
      where r.id = new.return_id;
      if v_line_total is null then raise exception 'return_line_not_found'; end if;
      if new.refund_amount > v_line_total then raise exception 'refund_exceeds_line_total'; end if;
    end if;
  end if;
  return new;
end;
$$;