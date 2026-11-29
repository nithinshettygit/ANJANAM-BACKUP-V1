-- Independent admin-only offline inventory and billing.
-- This migration does not reference or alter online products, orders, stock, or invoices.
-- Rollback: stop offline billing, then drop the offline_* tables, functions, and sequences
-- introduced here in reverse dependency order. Do not roll back after tax records have
-- been issued without exporting legally required records and obtaining approval.

begin;

create table public.offline_sales_settings (
  id smallint primary key default 1 check (id = 1),
  invoice_prefix text not null default 'OFF'
    check (invoice_prefix ~ '^[A-Z0-9/-]{1,7}$'),
  seller_state_code text not null default '32',
  seller_state_name text not null default 'Kerala',
  seller_gstin text,
  gst_registered boolean not null default false,
  updated_at timestamptz not null default now(),
  check (seller_state_code ~ '^[0-9]{2}$'),
  check (not gst_registered or nullif(btrim(seller_gstin), '') is not null)
);

insert into public.offline_sales_settings (id)
values (1)
on conflict (id) do nothing;

create table public.offline_products (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(btrim(name)) > 0),
  sku text not null unique check (length(btrim(sku)) > 0),
  barcode text unique,
  description text not null default '',
  cost_price numeric(12,2) not null check (cost_price >= 0),
  mrp numeric(12,2) not null check (mrp >= 0),
  offline_selling_price numeric(12,2) not null check (offline_selling_price >= 0),
  discount_percent numeric(6,3) not null default 0
    check (discount_percent >= 0 and discount_percent <= 100),
  hsn_code text,
  gst_rate numeric(6,3) not null default 0
    check (gst_rate >= 0 and gst_rate <= 100),
  tax_status text not null default 'taxable'
    check (tax_status in ('taxable', 'exempt', 'zero_rated')),
  price_includes_gst boolean not null default true,
  stock_quantity integer not null default 0 check (stock_quantity >= 0),
  is_archived boolean not null default false,
  archived_at timestamptz,
  created_by uuid not null default auth.uid(),
  updated_by uuid not null default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (offline_selling_price <= mrp or mrp = 0),
  check (tax_status <> 'taxable' or
    (hsn_code is not null and hsn_code ~ '^[0-9]{4}([0-9]{2}([0-9]{2})?)?$'))
);

create index offline_products_active_name_idx
  on public.offline_products (name) where not is_archived;
create index offline_products_active_stock_idx
  on public.offline_products (stock_quantity) where not is_archived;

create table public.offline_invoice_counter (
  id smallint primary key default 1 check (id = 1),
  next_number bigint not null default 1 check (next_number > 0)
);
insert into public.offline_invoice_counter (id) values (1)
on conflict (id) do nothing;

create table public.offline_credit_note_counter (
  id smallint primary key default 1 check (id = 1),
  next_number bigint not null default 1 check (next_number > 0)
);
insert into public.offline_credit_note_counter (id) values (1)
on conflict (id) do nothing;

create table public.offline_invoices (
  id uuid primary key default gen_random_uuid(),
  invoice_number text not null unique,
  invoice_date timestamptz not null default now(),
  invoice_status text not null default 'completed'
    check (invoice_status in ('completed', 'cancelled')),
  payment_method text not null
    check (payment_method in ('cash', 'card', 'upi', 'bank_transfer', 'credit', 'other')),
  payment_status text not null
    check (payment_status in ('paid', 'partially_paid', 'unpaid')),
  amount_paid numeric(12,2) not null default 0 check (amount_paid >= 0),
  amount_due numeric(12,2) not null default 0 check (amount_due >= 0),
  customer_name_original text,
  customer_name_invoice text,
  customer_phone text,
  customer_email text,
  customer_gstin text,
  customer_address_original text,
  customer_address_invoice text,
  customer_state_name text not null,
  customer_state_code text not null check (customer_state_code ~ '^[0-9]{2}$'),
  seller_legal_name text not null,
  seller_address text not null,
  seller_phone text,
  seller_email text,
  seller_gstin text,
  seller_state_name text not null,
  seller_state_code text not null check (seller_state_code ~ '^[0-9]{2}$'),
  gst_registered boolean not null,
  subtotal numeric(12,2) not null check (subtotal >= 0),
  discount_total numeric(12,2) not null check (discount_total >= 0),
  taxable_total numeric(12,2) not null check (taxable_total >= 0),
  cgst_total numeric(12,2) not null check (cgst_total >= 0),
  sgst_total numeric(12,2) not null check (sgst_total >= 0),
  igst_total numeric(12,2) not null check (igst_total >= 0),
  grand_total numeric(12,2) not null check (grand_total >= 0),
  cancellation_reason text,
  cancelled_at timestamptz,
  created_by uuid not null default auth.uid(),
  created_at timestamptz not null default now()
);
create index offline_invoices_date_idx on public.offline_invoices (invoice_date desc);
create index offline_invoices_status_idx on public.offline_invoices (invoice_status, invoice_date desc);

create table public.offline_invoice_payments (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid not null references public.offline_invoices(id) on delete restrict,
  payment_method text not null
    check (payment_method in ('cash', 'card', 'upi', 'bank_transfer', 'other')),
  amount numeric(12,2) not null check (amount > 0),
  reference text,
  recorded_by uuid not null default auth.uid(),
  created_at timestamptz not null default now()
);
create index offline_invoice_payments_invoice_date_idx
  on public.offline_invoice_payments (invoice_id, created_at desc);

create table public.offline_invoice_items (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid not null references public.offline_invoices(id) on delete restrict,
  product_id uuid not null references public.offline_products(id) on delete restrict,
  product_name text not null,
  sku text not null,
  hsn_code text,
  quantity integer not null check (quantity > 0),
  unit_price numeric(12,2) not null check (unit_price >= 0),
  discount_percent numeric(6,3) not null check (discount_percent >= 0 and discount_percent <= 100),
  discount_amount numeric(12,2) not null check (discount_amount >= 0),
  tax_status text not null check (tax_status in ('taxable', 'exempt', 'zero_rated')),
  gst_rate numeric(6,3) not null check (gst_rate >= 0 and gst_rate <= 100),
  price_includes_gst boolean not null,
  taxable_value numeric(12,2) not null check (taxable_value >= 0),
  cgst_amount numeric(12,2) not null check (cgst_amount >= 0),
  sgst_amount numeric(12,2) not null check (sgst_amount >= 0),
  igst_amount numeric(12,2) not null check (igst_amount >= 0),
  line_total numeric(12,2) not null check (line_total >= 0),
  created_at timestamptz not null default now()
);
create index offline_invoice_items_invoice_idx on public.offline_invoice_items (invoice_id);

create table public.offline_stock_movements (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.offline_products(id) on delete restrict,
  movement_type text not null check (movement_type in
    ('opening', 'addition', 'adjustment', 'sale', 'return', 'cancellation')),
  quantity_change integer not null check (quantity_change <> 0),
  quantity_after integer not null check (quantity_after >= 0),
  reason text not null,
  invoice_id uuid references public.offline_invoices(id) on delete restrict,
  actor_id uuid not null default auth.uid(),
  created_at timestamptz not null default now()
);
create index offline_stock_movements_product_date_idx
  on public.offline_stock_movements (product_id, created_at desc);

create table public.offline_returns (
  id uuid primary key default gen_random_uuid(),
  return_number bigint generated always as identity unique,
  invoice_id uuid not null references public.offline_invoices(id) on delete restrict,
  status text not null default 'pending_assessment'
    check (status in ('pending_assessment', 'accepted', 'rejected')),
  reason text not null,
  assessment_note text,
  restock_approved boolean not null default false,
  assessed_by uuid,
  assessed_at timestamptz,
  created_by uuid not null default auth.uid(),
  created_at timestamptz not null default now()
);
create index offline_returns_invoice_idx on public.offline_returns (invoice_id, created_at desc);

create table public.offline_return_items (
  id uuid primary key default gen_random_uuid(),
  return_id uuid not null references public.offline_returns(id) on delete restrict,
  invoice_item_id uuid not null references public.offline_invoice_items(id) on delete restrict,
  quantity integer not null check (quantity > 0),
  credit_amount numeric(12,2) not null check (credit_amount >= 0),
  created_at timestamptz not null default now(),
  unique (return_id, invoice_item_id)
);

create table public.offline_credit_notes (
  id uuid primary key default gen_random_uuid(),
  credit_note_number text not null unique,
  invoice_id uuid not null references public.offline_invoices(id) on delete restrict,
  return_id uuid references public.offline_returns(id) on delete restrict,
  reason text not null,
  total_amount numeric(12,2) not null check (total_amount >= 0),
  created_by uuid not null default auth.uid(),
  created_at timestamptz not null default now()
);
create table public.offline_credit_note_items (
  id uuid primary key default gen_random_uuid(),
  credit_note_id uuid not null references public.offline_credit_notes(id) on delete restrict,
  invoice_item_id uuid not null references public.offline_invoice_items(id) on delete restrict,
  quantity integer not null check (quantity > 0),
  taxable_value numeric(12,2) not null check (taxable_value >= 0),
  cgst_amount numeric(12,2) not null check (cgst_amount >= 0),
  sgst_amount numeric(12,2) not null check (sgst_amount >= 0),
  igst_amount numeric(12,2) not null check (igst_amount >= 0),
  total_amount numeric(12,2) not null check (total_amount >= 0)
);
create index offline_return_items_invoice_item_idx
  on public.offline_return_items (invoice_item_id);
create index offline_credit_note_items_invoice_item_idx
  on public.offline_credit_note_items (invoice_item_id);

create view public.offline_gst_reconciliation as
with document_lines as (
  select
    date_trunc('month', i.invoice_date)::date as tax_period,
    i.invoice_number as document_number,
    ii.hsn_code,
    ii.gst_rate,
    i.customer_state_code as place_of_supply_code,
    ii.quantity::numeric as quantity,
    ii.taxable_value,
    ii.cgst_amount,
    ii.sgst_amount,
    ii.igst_amount,
    ii.line_total as gross_value
  from public.offline_invoices i
  join public.offline_invoice_items ii on ii.invoice_id = i.id
  union all
  select
    date_trunc('month', cn.created_at)::date,
    cn.credit_note_number,
    ii.hsn_code,
    ii.gst_rate,
    i.customer_state_code,
    -cni.quantity::numeric,
    -cni.taxable_value,
    -cni.cgst_amount,
    -cni.sgst_amount,
    -cni.igst_amount,
    -cni.total_amount
  from public.offline_credit_notes cn
  join public.offline_invoices i on i.id = cn.invoice_id
  join public.offline_credit_note_items cni on cni.credit_note_id = cn.id
  join public.offline_invoice_items ii on ii.id = cni.invoice_item_id
)
select
  tax_period,
  document_number,
  hsn_code,
  gst_rate,
  place_of_supply_code,
  sum(quantity) as net_quantity,
  sum(taxable_value) as net_taxable_value,
  sum(cgst_amount) as net_cgst,
  sum(sgst_amount) as net_sgst,
  sum(igst_amount) as net_igst,
  sum(gross_value) as net_gross_value
from document_lines
group by tax_period, document_number, hsn_code, gst_rate, place_of_supply_code;
alter view public.offline_gst_reconciliation set (security_invoker = true);

create table public.offline_sales_audit (
  id bigint generated always as identity primary key,
  actor_id uuid not null default auth.uid(),
  action text not null,
  entity_type text not null,
  entity_id uuid not null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create index offline_sales_audit_entity_idx
  on public.offline_sales_audit (entity_type, entity_id, created_at desc);

do $$
declare
  table_name text;
begin
  foreach table_name in array array[
    'offline_sales_settings', 'offline_products', 'offline_invoice_counter',
    'offline_credit_note_counter', 'offline_invoices', 'offline_invoice_payments',
    'offline_invoice_items',
    'offline_stock_movements', 'offline_returns', 'offline_return_items',
    'offline_credit_notes', 'offline_credit_note_items', 'offline_sales_audit'
  ] loop
    execute format('alter table public.%I enable row level security', table_name);
    execute format('alter table public.%I force row level security', table_name);
    execute format('revoke all on public.%I from anon, authenticated', table_name);
  end loop;
end $$;

grant select on public.offline_sales_settings, public.offline_products,
  public.offline_invoices, public.offline_invoice_payments,
  public.offline_invoice_items, public.offline_stock_movements,
  public.offline_returns, public.offline_return_items, public.offline_credit_notes,
  public.offline_credit_note_items, public.offline_sales_audit,
  public.offline_gst_reconciliation to authenticated;

do $$
declare
  table_name text;
begin
  foreach table_name in array array[
    'offline_sales_settings', 'offline_products', 'offline_invoices',
    'offline_invoice_payments', 'offline_invoice_items', 'offline_stock_movements',
    'offline_returns',
    'offline_return_items', 'offline_credit_notes', 'offline_credit_note_items',
    'offline_sales_audit'
  ] loop
    execute format(
      'create policy %I on public.%I for select to authenticated using (public.is_admin())',
      table_name || '_admin_read', table_name
    );
  end loop;
end $$;

create or replace function public.update_offline_sales_settings(
  p_invoice_prefix text,
  p_seller_state_code text,
  p_seller_state_name text,
  p_seller_gstin text,
  p_gst_registered boolean
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  previous_settings jsonb;
  current_settings jsonb;
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'admin_required'; end if;
  if upper(btrim(coalesce(p_invoice_prefix, ''))) !~ '^[A-Z0-9/-]{1,7}$'
     or p_seller_state_code !~ '^[0-9]{2}$'
     or nullif(btrim(p_seller_state_name), '') is null then
    raise exception 'invalid_offline_sales_settings';
  end if;
  if p_gst_registered and (
    p_seller_gstin is null
    or upper(btrim(p_seller_gstin)) !~ '^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$'
    or left(upper(btrim(p_seller_gstin)), 2) <> p_seller_state_code
  ) then
    raise exception 'valid_seller_gstin_matching_state_required';
  end if;
  select to_jsonb(s) into previous_settings
  from public.offline_sales_settings s
  where s.id = 1
  for update;
  update public.offline_sales_settings
  set invoice_prefix = upper(btrim(p_invoice_prefix)),
      seller_state_code = p_seller_state_code,
      seller_state_name = btrim(p_seller_state_name),
      seller_gstin = nullif(upper(btrim(p_seller_gstin)), ''),
      gst_registered = p_gst_registered,
      updated_at = now()
  where id = 1;
  select to_jsonb(s) into current_settings
  from public.offline_sales_settings s
  where s.id = 1;
  insert into public.offline_sales_audit (action, entity_type, entity_id, details)
  values (
    'settings_updated',
    'settings',
    '00000000-0000-0000-0000-000000000001'::uuid,
    jsonb_build_object('before', previous_settings, 'after', current_settings)
  );
end;
$$;

create or replace function public.save_offline_product(
  p_product_id uuid,
  p_data jsonb,
  p_opening_stock integer default 0
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  product_id uuid;
  is_new boolean;
  product_name text := nullif(btrim(p_data->>'name'), '');
  product_sku text := nullif(btrim(p_data->>'sku'), '');
  product_hsn text := nullif(btrim(p_data->>'hsn_code'), '');
  product_rate numeric := coalesce(nullif(p_data->>'gst_rate', '')::numeric, 0);
  starting_stock integer := coalesce(p_opening_stock, 0);
  previous_product jsonb;
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'admin_required'; end if;
  if product_name is null or product_sku is null then raise exception 'name_and_sku_required'; end if;
  if product_rate < 0 or product_rate > 100 or starting_stock < 0 then raise exception 'invalid_product_data'; end if;
  if coalesce(p_data->>'tax_status', 'taxable') = 'taxable' and product_hsn is null then
    raise exception 'hsn_required_for_taxable_product';
  end if;

  is_new := p_product_id is null;
  if is_new then
    insert into public.offline_products (
      name, sku, barcode, description, cost_price, mrp, offline_selling_price,
      discount_percent, hsn_code, gst_rate, tax_status, price_includes_gst,
      stock_quantity, created_by, updated_by
    ) values (
      product_name, product_sku, nullif(btrim(p_data->>'barcode'), ''),
      coalesce(p_data->>'description', ''),
      coalesce(nullif(p_data->>'cost_price', '')::numeric, 0),
      coalesce(nullif(p_data->>'mrp', '')::numeric, 0),
      coalesce(nullif(p_data->>'offline_selling_price', '')::numeric, 0),
      coalesce(nullif(p_data->>'discount_percent', '')::numeric, 0),
      product_hsn, product_rate, coalesce(p_data->>'tax_status', 'taxable'),
      coalesce((p_data->>'price_includes_gst')::boolean, true),
      starting_stock, auth.uid(), auth.uid()
    ) returning id into product_id;
    if starting_stock > 0 then
      insert into public.offline_stock_movements
        (product_id, movement_type, quantity_change, quantity_after, reason)
      values (product_id, 'opening', starting_stock, starting_stock, 'Opening stock');
    end if;
  else
    select to_jsonb(p) into previous_product
    from public.offline_products p
    where p.id = p_product_id
    for update;
    if previous_product is null then raise exception 'offline_product_not_found'; end if;
    update public.offline_products
    set name = product_name,
        sku = product_sku,
        barcode = nullif(btrim(p_data->>'barcode'), ''),
        description = coalesce(p_data->>'description', ''),
        cost_price = coalesce(nullif(p_data->>'cost_price', '')::numeric, 0),
        mrp = coalesce(nullif(p_data->>'mrp', '')::numeric, 0),
        offline_selling_price = coalesce(nullif(p_data->>'offline_selling_price', '')::numeric, 0),
        discount_percent = coalesce(nullif(p_data->>'discount_percent', '')::numeric, 0),
        hsn_code = product_hsn,
        gst_rate = product_rate,
        tax_status = coalesce(p_data->>'tax_status', 'taxable'),
        price_includes_gst = coalesce((p_data->>'price_includes_gst')::boolean, true),
        is_archived = coalesce((p_data->>'is_archived')::boolean, false),
        archived_at = case when coalesce((p_data->>'is_archived')::boolean, false)
          then coalesce(archived_at, now()) else null end,
        updated_by = auth.uid(),
        updated_at = now()
    where id = p_product_id
    returning id into product_id;
    if product_id is null then raise exception 'offline_product_not_found'; end if;
  end if;

  insert into public.offline_sales_audit (action, entity_type, entity_id, details)
  values (case when is_new then 'product_created' else 'product_updated' end,
          'product', product_id,
          jsonb_build_object(
            'before', previous_product,
            'after', (select to_jsonb(p) from public.offline_products p where p.id = product_id)
          ));
  return product_id;
end;
$$;

create or replace function public.adjust_offline_stock(
  p_product_id uuid,
  p_quantity_change integer,
  p_reason text,
  p_movement_type text default 'adjustment'
)
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  new_quantity integer;
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'admin_required'; end if;
  if p_quantity_change = 0 or nullif(btrim(p_reason), '') is null then
    raise exception 'quantity_change_and_reason_required';
  end if;
  if p_movement_type not in ('addition', 'adjustment') then raise exception 'invalid_stock_movement_type'; end if;
  if p_movement_type = 'addition' and p_quantity_change < 0 then
    raise exception 'stock_addition_must_be_positive';
  end if;
  update public.offline_products
  set stock_quantity = stock_quantity + p_quantity_change,
      updated_by = auth.uid(),
      updated_at = now()
  where id = p_product_id and stock_quantity + p_quantity_change >= 0
  returning stock_quantity into new_quantity;
  if new_quantity is null then raise exception 'offline_product_missing_or_insufficient_stock'; end if;
  insert into public.offline_stock_movements
    (product_id, movement_type, quantity_change, quantity_after, reason)
  values (p_product_id, p_movement_type, p_quantity_change, new_quantity, btrim(p_reason));
  insert into public.offline_sales_audit (action, entity_type, entity_id, details)
  values ('stock_adjusted', 'product', p_product_id,
          jsonb_build_object('delta', p_quantity_change, 'balance', new_quantity, 'reason', btrim(p_reason)));
  return new_quantity;
end;
$$;

create or replace function public.complete_offline_sale(
  p_items jsonb,
  p_payment_method text,
  p_amount_paid numeric,
  p_customer_name text,
  p_customer_invoice_name text,
  p_customer_phone text,
  p_customer_email text,
  p_customer_gstin text,
  p_customer_address_original text,
  p_customer_address_invoice text,
  p_customer_state_name text,
  p_customer_state_code text
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_invoice_id uuid;
  v_number bigint;
  v_prefix text;
  v_seller_state_code text;
  v_seller_state_name text;
  v_seller_gstin text;
  v_gst_registered boolean;
  v_seller_name text;
  v_seller_address text;
  v_seller_phone text;
  v_seller_email text;
  v_invoice_number text;
  v_subtotal numeric(12,2) := 0;
  v_discount_total numeric(12,2) := 0;
  v_taxable_total numeric(12,2) := 0;
  v_cgst_total numeric(12,2) := 0;
  v_sgst_total numeric(12,2) := 0;
  v_igst_total numeric(12,2) := 0;
  v_grand_total numeric(12,2) := 0;
  v_paid numeric(12,2) := coalesce(p_amount_paid, 0);
  v_item jsonb;
  v_product public.offline_products%rowtype;
  v_quantity integer;
  v_gross numeric(12,2);
  v_discount numeric(12,2);
  v_net numeric(12,2);
  v_rate numeric(6,3);
  v_taxable numeric(12,2);
  v_tax numeric(12,2);
  v_cgst numeric(12,2);
  v_sgst numeric(12,2);
  v_igst numeric(12,2);
  v_line_total numeric(12,2);
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'admin_required'; end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' then
    raise exception 'sale_items_required';
  end if;
  if jsonb_array_length(p_items) = 0 then raise exception 'sale_items_required'; end if;
  if p_payment_method not in ('cash', 'card', 'upi', 'bank_transfer', 'credit', 'other') then raise exception 'invalid_payment_method'; end if;
  if p_payment_method = 'credit' and v_paid > 0 then
    raise exception 'credit_sale_cannot_record_payment';
  end if;
  if p_customer_state_code !~ '^[0-9]{2}$' or nullif(btrim(p_customer_state_name), '') is null then
    raise exception 'customer_state_required';
  end if;

  select invoice_prefix, seller_state_code, seller_state_name, seller_gstin, gst_registered
    into v_prefix, v_seller_state_code, v_seller_state_name, v_seller_gstin, v_gst_registered
  from public.offline_sales_settings where id = 1;
  select seller_legal_name, seller_address, seller_phone, seller_email
    into v_seller_name, v_seller_address, v_seller_phone, v_seller_email
  from public.document_settings where id = 1;
  if nullif(btrim(v_seller_name), '') is null or nullif(btrim(v_seller_address), '') is null then
    raise exception 'seller_document_settings_required';
  end if;
  if v_gst_registered and (
    v_seller_gstin is null
    or upper(btrim(v_seller_gstin)) !~ '^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$'
    or left(upper(btrim(v_seller_gstin)), 2) <> v_seller_state_code
  ) then raise exception 'valid_seller_gstin_matching_state_required'; end if;
  if nullif(btrim(p_customer_gstin), '') is not null and (
    upper(btrim(p_customer_gstin)) !~ '^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$'
    or left(upper(btrim(p_customer_gstin)), 2) <> p_customer_state_code
  ) then raise exception 'valid_customer_gstin_matching_state_required'; end if;

  update public.offline_invoice_counter
  set next_number = next_number + 1
  where id = 1
  returning next_number - 1 into v_number;
  v_invoice_number := v_prefix || '-' || lpad(v_number::text, 7, '0');
  insert into public.offline_invoices (
    id, invoice_number, payment_method, payment_status, amount_paid, amount_due,
    customer_name_original, customer_name_invoice, customer_phone, customer_email, customer_gstin,
    customer_address_original, customer_address_invoice, customer_state_name, customer_state_code,
    seller_legal_name, seller_address, seller_phone, seller_email, seller_gstin,
    seller_state_name, seller_state_code, gst_registered,
    subtotal, discount_total, taxable_total, cgst_total, sgst_total, igst_total, grand_total
  ) values (
    gen_random_uuid(), v_invoice_number, p_payment_method, 'unpaid', 0, 0,
    nullif(btrim(p_customer_name), ''), nullif(btrim(p_customer_invoice_name), ''),
    nullif(btrim(p_customer_phone), ''),
    nullif(btrim(p_customer_email), ''), nullif(upper(btrim(p_customer_gstin)), ''),
    nullif(btrim(p_customer_address_original), ''), nullif(btrim(p_customer_address_invoice), ''),
    btrim(p_customer_state_name), p_customer_state_code,
    v_seller_name, v_seller_address, v_seller_phone, v_seller_email,
    case when v_gst_registered then v_seller_gstin else null end,
    v_seller_state_name, v_seller_state_code, v_gst_registered,
    0, 0, 0, 0, 0, 0, 0
  ) returning id into v_invoice_id;

  for v_item in select value from jsonb_array_elements(p_items) loop
    v_quantity := (v_item->>'quantity')::integer;
    if v_quantity is null or v_quantity <= 0 then raise exception 'invalid_sale_quantity'; end if;
    select * into v_product
    from public.offline_products
    where id = (v_item->>'product_id')::uuid and not is_archived
    for update;
    if not found then raise exception 'offline_product_unavailable'; end if;
    if v_product.stock_quantity < v_quantity then
      raise exception 'insufficient_offline_stock:%', v_product.sku;
    end if;

    v_rate := case when v_gst_registered and v_product.tax_status = 'taxable'
      then v_product.gst_rate else 0 end;
    v_gross := round(v_product.offline_selling_price * v_quantity, 2);
    v_discount := round(v_gross * v_product.discount_percent / 100, 2);
    v_net := v_gross - v_discount;
    if v_product.price_includes_gst and v_rate > 0 then
      v_taxable := round(v_net / (1 + v_rate / 100), 2);
      v_tax := v_net - v_taxable;
      v_line_total := v_net;
    else
      v_taxable := v_net;
      v_tax := round(v_taxable * v_rate / 100, 2);
      v_line_total := v_taxable + v_tax;
    end if;
    if v_rate = 0 then
      v_taxable := v_net;
      v_tax := 0;
      v_line_total := v_net;
    end if;
    if v_seller_state_code = p_customer_state_code then
      v_cgst := round(v_tax / 2, 2);
      v_sgst := v_tax - v_cgst;
      v_igst := 0;
    else
      v_cgst := 0;
      v_sgst := 0;
      v_igst := v_tax;
    end if;
    insert into public.offline_invoice_items (
      invoice_id, product_id, product_name, sku, hsn_code, quantity, unit_price,
      discount_percent, discount_amount, tax_status, gst_rate, price_includes_gst,
      taxable_value, cgst_amount, sgst_amount, igst_amount, line_total
    ) values (
      v_invoice_id, v_product.id, v_product.name, v_product.sku, v_product.hsn_code,
      v_quantity, v_product.offline_selling_price, v_product.discount_percent,
      v_discount, v_product.tax_status, v_rate, v_product.price_includes_gst,
      v_taxable, v_cgst, v_sgst, v_igst, v_line_total
    );
    update public.offline_products
    set stock_quantity = stock_quantity - v_quantity, updated_by = auth.uid(), updated_at = now()
    where id = v_product.id;
    insert into public.offline_stock_movements
      (product_id, movement_type, quantity_change, quantity_after, reason, invoice_id)
    values (v_product.id, 'sale', -v_quantity, v_product.stock_quantity - v_quantity,
            'Offline sale ' || v_invoice_number, v_invoice_id);

    v_subtotal := v_subtotal + v_gross;
    v_discount_total := v_discount_total + v_discount;
    v_taxable_total := v_taxable_total + v_taxable;
    v_cgst_total := v_cgst_total + v_cgst;
    v_sgst_total := v_sgst_total + v_sgst;
    v_igst_total := v_igst_total + v_igst;
    v_grand_total := v_grand_total + v_line_total;
  end loop;

  if v_paid < 0 or v_paid > v_grand_total then raise exception 'invalid_payment_amount'; end if;
  update public.offline_invoices
  set subtotal = v_subtotal, discount_total = v_discount_total,
      taxable_total = v_taxable_total, cgst_total = v_cgst_total,
      sgst_total = v_sgst_total, igst_total = v_igst_total,
      grand_total = v_grand_total, amount_paid = v_paid,
      amount_due = v_grand_total - v_paid,
      payment_status = case when v_paid = v_grand_total then 'paid'
        when v_paid = 0 then 'unpaid' else 'partially_paid' end
  where id = v_invoice_id;
  if v_paid > 0 then
    insert into public.offline_invoice_payments
      (invoice_id, payment_method, amount)
    values (v_invoice_id, p_payment_method, v_paid);
  end if;

  insert into public.offline_sales_audit (action, entity_type, entity_id, details)
  values ('sale_completed', 'invoice', v_invoice_id,
          jsonb_build_object('invoice_number', v_invoice_number, 'grand_total', v_grand_total));
  return v_invoice_id;
end;
$$;

create or replace function public.record_offline_payment(
  p_invoice_id uuid,
  p_payment_method text,
  p_amount numeric,
  p_reference text
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_invoice public.offline_invoices%rowtype;
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'admin_required'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'positive_payment_amount_required'; end if;
  if p_payment_method not in ('cash', 'card', 'upi', 'bank_transfer', 'other') then
    raise exception 'invalid_payment_method';
  end if;
  select * into v_invoice
  from public.offline_invoices
  where id = p_invoice_id and invoice_status = 'completed'
  for update;
  if not found then raise exception 'completed_offline_invoice_required'; end if;
  if p_amount > v_invoice.amount_due then raise exception 'payment_exceeds_amount_due'; end if;

  insert into public.offline_invoice_payments
    (invoice_id, payment_method, amount, reference)
  values (p_invoice_id, p_payment_method, p_amount, nullif(btrim(p_reference), ''));
  update public.offline_invoices
  set amount_paid = amount_paid + p_amount,
      amount_due = amount_due - p_amount,
      payment_status = case
        when amount_due - p_amount = 0 then 'paid'
        else 'partially_paid'
      end
  where id = p_invoice_id;
  insert into public.offline_sales_audit (action, entity_type, entity_id, details)
  values ('payment_recorded', 'invoice', p_invoice_id,
          jsonb_build_object('amount', p_amount, 'payment_method', p_payment_method));
end;
$$;

create or replace function public.request_offline_return(
  p_invoice_id uuid,
  p_items jsonb,
  p_reason text
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_return_id uuid;
  v_item jsonb;
  v_invoice_item public.offline_invoice_items%rowtype;
  v_quantity integer;
  v_already integer;
  v_already_credit numeric(12,2);
  v_credit numeric(12,2);
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'admin_required'; end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array'
     or nullif(btrim(p_reason), '') is null then
    raise exception 'return_items_and_reason_required';
  end if;
  if jsonb_array_length(p_items) = 0 then raise exception 'return_items_and_reason_required'; end if;
  perform 1 from public.offline_invoices
  where id = p_invoice_id and invoice_status = 'completed'
  for update;
  if not found then raise exception 'completed_offline_invoice_required'; end if;
  insert into public.offline_returns (invoice_id, reason)
  values (p_invoice_id, btrim(p_reason)) returning id into v_return_id;
  for v_item in select value from jsonb_array_elements(p_items) loop
    v_quantity := (v_item->>'quantity')::integer;
    if v_quantity is null or v_quantity <= 0 then raise exception 'invalid_return_quantity'; end if;
    select * into v_invoice_item from public.offline_invoice_items
    where id = (v_item->>'invoice_item_id')::uuid and invoice_id = p_invoice_id
    for update;
    if not found then raise exception 'offline_invoice_item_not_found'; end if;
    select coalesce(sum(ri.quantity), 0)::integer,
      coalesce(sum(ri.credit_amount), 0)::numeric(12,2)
      into v_already, v_already_credit
      from public.offline_return_items ri
      join public.offline_returns r on r.id = ri.return_id
      where ri.invoice_item_id = v_invoice_item.id and r.status <> 'rejected';
    if v_quantity + v_already > v_invoice_item.quantity then raise exception 'return_quantity_exceeds_sold'; end if;
    v_credit := round(v_invoice_item.line_total * (v_quantity + v_already) /
      v_invoice_item.quantity, 2) - v_already_credit;
    insert into public.offline_return_items (return_id, invoice_item_id, quantity, credit_amount)
    values (v_return_id, v_invoice_item.id, v_quantity, v_credit);
  end loop;
  insert into public.offline_sales_audit (action, entity_type, entity_id, details)
  values ('return_requested', 'return', v_return_id, jsonb_build_object('invoice_id', p_invoice_id));
  return v_return_id;
end;
$$;

create or replace function public.assess_offline_return(
  p_return_id uuid,
  p_accept boolean,
  p_restocked boolean,
  p_note text
)
returns text
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_return public.offline_returns%rowtype;
  v_credit_id uuid;
  v_credit_no bigint;
  v_amount numeric(12,2) := 0;
  v_credit numeric(12,2);
  v_taxable numeric(12,2);
  v_cgst numeric(12,2);
  v_sgst numeric(12,2);
  v_igst numeric(12,2);
  v_rounding numeric(12,2);
  v_line record;
  v_quantity_after integer;
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'admin_required'; end if;
  select * into v_return from public.offline_returns where id = p_return_id for update;
  if not found or v_return.status <> 'pending_assessment' then raise exception 'pending_offline_return_required'; end if;
  if p_restocked and not p_accept then raise exception 'rejected_return_cannot_be_restocked'; end if;
  if nullif(btrim(p_note), '') is null then raise exception 'assessment_note_required'; end if;
  update public.offline_returns
  set status = case when p_accept then 'accepted' else 'rejected' end,
      restock_approved = p_restocked, assessment_note = btrim(p_note),
      assessed_by = auth.uid(), assessed_at = now()
  where id = p_return_id;

  if p_accept then
    update public.offline_credit_note_counter set next_number = next_number + 1
      where id = 1 returning next_number - 1 into v_credit_no;
    insert into public.offline_credit_notes (
      credit_note_number, invoice_id, return_id, reason, total_amount
    ) values (
      'CN-' || lpad(v_credit_no::text, 7, '0'), v_return.invoice_id,
      p_return_id, 'Accepted return: ' || v_return.reason,
      (select coalesce(sum(credit_amount), 0) from public.offline_return_items where return_id = p_return_id)
    ) returning id into v_credit_id;
    for v_line in
      select ri.quantity, ri.credit_amount, ii.id as invoice_item_id, ii.product_id,
        round(ii.taxable_value * ri.quantity / ii.quantity, 2) as taxable,
        round(ii.cgst_amount * ri.quantity / ii.quantity, 2) as cgst,
        round(ii.sgst_amount * ri.quantity / ii.quantity, 2) as sgst,
        round(ii.igst_amount * ri.quantity / ii.quantity, 2) as igst
      from public.offline_return_items ri
      join public.offline_invoice_items ii on ii.id = ri.invoice_item_id
      where ri.return_id = p_return_id
    loop
      v_credit := v_line.credit_amount;
      v_taxable := v_line.taxable;
      v_cgst := v_line.cgst;
      v_sgst := v_line.sgst;
      v_igst := v_line.igst;
      v_rounding := v_credit - v_taxable - v_cgst - v_sgst - v_igst;
      if v_igst > 0 then
        v_igst := v_igst + v_rounding;
      elsif v_sgst > 0 then
        v_sgst := v_sgst + v_rounding;
      elsif v_cgst > 0 then
        v_cgst := v_cgst + v_rounding;
      else
        v_taxable := v_taxable + v_rounding;
      end if;
      insert into public.offline_credit_note_items
        (credit_note_id, invoice_item_id, quantity, taxable_value, cgst_amount, sgst_amount, igst_amount, total_amount)
      values (v_credit_id, v_line.invoice_item_id, v_line.quantity, v_taxable,
              v_cgst, v_sgst, v_igst, v_credit);
      v_amount := v_amount + v_credit;
      if p_restocked then
        update public.offline_products set stock_quantity = stock_quantity + v_line.quantity,
          updated_by = auth.uid(), updated_at = now()
        where id = v_line.product_id returning stock_quantity into v_quantity_after;
        insert into public.offline_stock_movements
          (product_id, movement_type, quantity_change, quantity_after, reason, invoice_id)
        values (v_line.product_id, 'return', v_line.quantity, v_quantity_after,
                'Assessed return credit note ' || (select credit_note_number from public.offline_credit_notes where id = v_credit_id),
                v_return.invoice_id);
      end if;
    end loop;
  end if;
  insert into public.offline_sales_audit (action, entity_type, entity_id, details)
  values (case when p_accept then 'return_accepted' else 'return_rejected' end, 'return', p_return_id,
          jsonb_build_object('restocked', p_restocked, 'note', btrim(p_note), 'credit_amount', v_amount));
  return case when p_accept then (select credit_note_number from public.offline_credit_notes where id = v_credit_id)
    else 'rejected' end;
end;
$$;

create or replace function public.cancel_offline_sale(p_invoice_id uuid, p_reason text)
returns text
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_invoice public.offline_invoices%rowtype;
  v_credit_id uuid;
  v_credit_no bigint;
  v_line record;
  v_quantity_after integer;
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'admin_required'; end if;
  if nullif(btrim(p_reason), '') is null then raise exception 'cancellation_reason_required'; end if;
  select * into v_invoice from public.offline_invoices where id = p_invoice_id for update;
  if not found or v_invoice.invoice_status <> 'completed' then raise exception 'completed_offline_invoice_required'; end if;
  if exists (select 1 from public.offline_returns where invoice_id = p_invoice_id and status <> 'rejected') then
    raise exception 'invoice_has_active_return';
  end if;

  update public.offline_credit_note_counter set next_number = next_number + 1
    where id = 1 returning next_number - 1 into v_credit_no;
  insert into public.offline_credit_notes
    (credit_note_number, invoice_id, reason, total_amount)
  values ('CN-' || lpad(v_credit_no::text, 7, '0'), p_invoice_id,
          'Invoice cancellation: ' || btrim(p_reason), v_invoice.grand_total)
  returning id into v_credit_id;
  for v_line in
    select id, product_id, quantity, taxable_value, cgst_amount, sgst_amount, igst_amount, line_total
    from public.offline_invoice_items where invoice_id = p_invoice_id
  loop
    insert into public.offline_credit_note_items
      (credit_note_id, invoice_item_id, quantity, taxable_value, cgst_amount, sgst_amount, igst_amount, total_amount)
    values (v_credit_id, v_line.id, v_line.quantity, v_line.taxable_value, v_line.cgst_amount,
            v_line.sgst_amount, v_line.igst_amount, v_line.line_total);
    update public.offline_products set stock_quantity = stock_quantity + v_line.quantity,
      updated_by = auth.uid(), updated_at = now()
    where id = v_line.product_id returning stock_quantity into v_quantity_after;
    insert into public.offline_stock_movements
      (product_id, movement_type, quantity_change, quantity_after, reason, invoice_id)
    values (v_line.product_id, 'cancellation', v_line.quantity, v_quantity_after,
            'Cancelled invoice ' || v_invoice.invoice_number, p_invoice_id);
  end loop;
  update public.offline_invoices
  set invoice_status = 'cancelled', cancellation_reason = btrim(p_reason), cancelled_at = now()
  where id = p_invoice_id;
  insert into public.offline_sales_audit (action, entity_type, entity_id, details)
  values ('sale_cancelled', 'invoice', p_invoice_id,
          jsonb_build_object('credit_note_id', v_credit_id, 'reason', btrim(p_reason)));
  return 'CN-' || lpad(v_credit_no::text, 7, '0');
end;
$$;

revoke all on function public.update_offline_sales_settings(text, text, text, text, boolean) from public, anon;
revoke all on function public.save_offline_product(uuid, jsonb, integer) from public, anon;
revoke all on function public.adjust_offline_stock(uuid, integer, text, text) from public, anon;
revoke all on function public.complete_offline_sale(jsonb, text, numeric, text, text, text, text, text, text, text, text, text) from public, anon;
revoke all on function public.record_offline_payment(uuid, text, numeric, text) from public, anon;
revoke all on function public.request_offline_return(uuid, jsonb, text) from public, anon;
revoke all on function public.assess_offline_return(uuid, boolean, boolean, text) from public, anon;
revoke all on function public.cancel_offline_sale(uuid, text) from public, anon;

grant execute on function public.update_offline_sales_settings(text, text, text, text, boolean) to authenticated;
grant execute on function public.save_offline_product(uuid, jsonb, integer) to authenticated;
grant execute on function public.adjust_offline_stock(uuid, integer, text, text) to authenticated;
grant execute on function public.complete_offline_sale(jsonb, text, numeric, text, text, text, text, text, text, text, text, text) to authenticated;
grant execute on function public.record_offline_payment(uuid, text, numeric, text) to authenticated;
grant execute on function public.request_offline_return(uuid, jsonb, text) to authenticated;
grant execute on function public.assess_offline_return(uuid, boolean, boolean, text) to authenticated;
grant execute on function public.cancel_offline_sale(uuid, text) to authenticated;

commit;
