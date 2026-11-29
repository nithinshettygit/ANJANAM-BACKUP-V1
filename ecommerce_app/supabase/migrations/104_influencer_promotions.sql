-- Safe migration: adds influencer and promotion tables without altering legacy orders.
-- This mirrors a minimal production-safe approach: immutable snapshot rows are stored separately.

create extension if not exists pgcrypto;

create table if not exists public.influencers (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  email text,
  phone text,
  status text not null default 'active' check (status in ('active', 'inactive', 'blocked')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create trigger trg_influencers_updated_at
before update on public.influencers
for each row execute function public.set_updated_at();

create table if not exists public.promotions (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  influencer_id uuid references public.influencers(id) on delete set null,
  discount_type text not null default 'percentage' check (discount_type in ('percentage', 'fixed')),
  discount_value numeric(12,2) not null default 0 check (discount_value >= 0),
  commission_type text not null default 'percentage' check (commission_type in ('percentage', 'fixed')),
  commission_value numeric(12,2) not null default 0 check (commission_value >= 0),
  applicable_product_ids uuid[] not null default '{}',
  minimum_order_value numeric(12,2) not null default 0 check (minimum_order_value >= 0),
  maximum_discount numeric(12,2) default null,
  usage_limit integer,
  per_user_usage_limit integer,
  valid_from timestamptz,
  valid_until timestamptz,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create trigger trg_promotions_updated_at
before update on public.promotions
for each row execute function public.set_updated_at();

create table if not exists public.promotion_usage (
  id uuid primary key default gen_random_uuid(),
  promotion_id uuid not null references public.promotions(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  order_id uuid not null references public.orders(id) on delete cascade,
  used_at timestamptz not null default now(),
  unique (promotion_id, order_id)
);

create index if not exists idx_promotion_usage_promotion_user
  on public.promotion_usage (promotion_id, user_id);

create table if not exists public.order_promotion_attribution (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null unique references public.orders(id) on delete cascade,
  promotion_id uuid references public.promotions(id) on delete set null,
  coupon_code_snapshot text,
  influencer_id uuid references public.influencers(id) on delete set null,
  eligible_amount_before_discount numeric(12,2) not null default 0,
  discount_amount numeric(12,2) not null default 0,
  commission_type text not null default 'percentage',
  commission_value numeric(12,2) not null default 0,
  commission_amount numeric(12,2) not null default 0,
  created_at timestamptz not null default now()
);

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
  where pu.promotion_id = v_promo.id;

  if v_promo.usage_limit is not null and v_total_usage >= v_promo.usage_limit then
    return json_build_object('valid', false, 'error', 'Usage limit reached for this promotion.');
  end if;

  if p_user_id is not null then
    select count(*) into v_user_usage
    from public.promotion_usage pu
    where pu.promotion_id = v_promo.id and pu.user_id = p_user_id;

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

revoke all on function public.validate_promotion_code(text, uuid, jsonb) from public;
grant execute on function public.validate_promotion_code(text, uuid, jsonb) to authenticated;

create or replace function public.record_order_promotion_snapshot(
  p_order_id uuid,
  p_promotion_id uuid,
  p_coupon_code text,
  p_influencer_id uuid,
  p_eligible_amount_before_discount numeric,
  p_discount_amount numeric,
  p_commission_type text,
  p_commission_value numeric,
  p_commission_amount numeric
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.order_promotion_attribution (
    order_id,
    promotion_id,
    coupon_code_snapshot,
    influencer_id,
    eligible_amount_before_discount,
    discount_amount,
    commission_type,
    commission_value,
    commission_amount
  ) values (
    p_order_id,
    p_promotion_id,
    p_coupon_code,
    p_influencer_id,
    coalesce(p_eligible_amount_before_discount, 0),
    coalesce(p_discount_amount, 0),
    coalesce(p_commission_type, 'percentage'),
    coalesce(p_commission_value, 0),
    coalesce(p_commission_amount, 0)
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
    created_at = now();
end;
$$;

revoke all on function public.record_order_promotion_snapshot(uuid, uuid, text, uuid, numeric, numeric, text, numeric, numeric) from public;
grant execute on function public.record_order_promotion_snapshot(uuid, uuid, text, uuid, numeric, numeric, text, numeric, numeric) to authenticated;
