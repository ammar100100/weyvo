-- WEYVO wood storefront: reviewed draft, apply only to the WEYVO project.
-- Existing bracelet tables are not modified. Shipping and checkout default OFF.
begin;
create table public.wood_products (
 slug text primary key, title text not null, description text not null, active boolean not null default true,
 medium_price integer not null check(medium_price>=0), large_price integer not null check(large_price>=0),
 medium_stock integer not null default 0 check(medium_stock>=0), large_stock integer not null default 0 check(large_stock>=0)
);
create table public.wood_store_settings (
 id boolean primary key default true check(id), checkout_enabled boolean not null default false,
 gift_price integer not null default 150 check(gift_price>=0), engraving_price integer not null default 100 check(engraving_price>=0),
 shipping_fee integer check(shipping_fee>=0)
);
insert into public.wood_store_settings(id) values(true);
insert into public.wood_products(slug,title,description,medium_price,large_price) values
('the-monogram','The Monogram','Personalized family monogram',799,999),
('the-couple','The Couple','Personalized couple names',799,999),
('the-family','The Family','Personalized family name',799,999),
('mamas-kitchen','Mama''s Kitchen','Personalized kitchen board',799,999),
('arabic-signature','Arabic Signature','Personalized Arabic name',799,999),
('the-love-letter','The Love Letter','Personalized gift message',799,999);
create table public.wood_orders (
 id uuid primary key default gen_random_uuid(), request_id uuid unique not null,
 tracking_token uuid unique not null default gen_random_uuid(), created_at timestamptz not null default now(),
 customer_name text not null, phone text not null, governorate text not null, address text not null,
 subtotal integer not null check(subtotal>=0), shipping_fee integer not null check(shipping_fee>=0),
 total integer not null check(total=subtotal+shipping_fee),
 status text not null default 'pending' check(status in ('pending','confirmed','production','shipped','delivered','cancelled')),
 payment_method text not null default 'cash_on_delivery' check(payment_method='cash_on_delivery')
);
create index wood_orders_phone_created_idx on public.wood_orders(phone,created_at desc);
create table public.wood_order_items (
 id uuid primary key default gen_random_uuid(), order_id uuid not null references public.wood_orders(id),
 product_slug text not null references public.wood_products(slug), product_title text not null,
 size text not null check(size in ('medium','large')), engraving text not null, gift_box boolean not null,
 back_engraving text not null default '', quantity integer not null check(quantity between 1 and 20),
 unit_price integer not null check(unit_price>=0), line_total integer generated always as (quantity*unit_price) stored
);
create index wood_order_items_order_idx on public.wood_order_items(order_id);
alter table public.wood_products enable row level security;
alter table public.wood_store_settings enable row level security;
alter table public.wood_orders enable row level security;
alter table public.wood_order_items enable row level security;
revoke all on public.wood_products,public.wood_store_settings,public.wood_orders,public.wood_order_items from public,anon,authenticated;
grant select on public.wood_products,public.wood_store_settings to anon,authenticated;
create policy wood_products_public_read on public.wood_products for select to anon,authenticated using(active);
create policy wood_settings_read on public.wood_store_settings for select to anon,authenticated using(true);
grant select,insert,update on public.wood_products,public.wood_store_settings,public.wood_orders,public.wood_order_items to service_role;
-- Atomic, service-only checkout. Server generates authoritative totals and validates quantities.
create function public.wood_checkout(p_request uuid,p_name text,p_phone text,p_governorate text,p_address text,p_items jsonb,p_expected_total integer)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare cfg public.wood_store_settings%rowtype; pr public.wood_products%rowtype; item jsonb;
oid uuid; tok uuid; subtotal_value integer:=0; unit_value integer; quantity_value integer; size_value text;
engraving_value text; back_value text; gift_value boolean; records jsonb:='[]'::jsonb; existing public.wood_orders%rowtype;
begin
 if p_request is null or p_name is null or length(btrim(p_name)) not between 2 and 100
 or p_phone is null or p_phone !~ '^01[0125][0-9]{8}$'
 or p_address is null or length(btrim(p_address)) not between 8 and 500
 or p_governorate is null or length(btrim(p_governorate)) not between 2 and 80
 or p_items is null or jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items) not between 1 and 12 then
 raise exception 'INVALID_ORDER' using errcode='22023'; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_request::text,0));
 select * into existing from public.wood_orders where request_id=p_request;
 if found then
 if existing.phone<>p_phone then raise exception 'INVALID_ORDER' using errcode='22023'; end if;
 return jsonb_build_object('id',existing.id,'tracking_token',existing.tracking_token,'total',existing.total,'status',existing.status); end if;
 select * into cfg from public.wood_store_settings where id=true;
 if not found or not cfg.checkout_enabled or cfg.shipping_fee is null then raise exception 'CHECKOUT_DISABLED' using errcode='22023'; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_phone,1));
 if (select count(*) from public.wood_orders where phone=p_phone and created_at>now()-interval '15 minutes')>=3 then raise exception 'RATE_LIMIT' using errcode='22023'; end if;
 for item in select value from jsonb_array_elements(p_items) order by value->>'slug',value->>'size' loop
  quantity_value:=(item->>'quantity')::integer; size_value:=item->>'size';
  engraving_value:=btrim(coalesce(item->>'engraving','')); back_value:=btrim(coalesce(item->>'back_engraving','')); gift_value:=coalesce((item->>'gift_box')::boolean,false);
  if quantity_value is null or quantity_value not between 1 and 20 or size_value is null or size_value not in ('medium','large') or length(engraving_value) not between 1 and 36 or length(back_value)>100 then raise exception 'INVALID_ITEM' using errcode='22023'; end if;
  select * into pr from public.wood_products where slug=item->>'slug' and active for update;
  if not found then raise exception 'UNAVAILABLE_PRODUCT' using errcode='22023'; end if;
  if size_value='medium' then
   if pr.medium_stock<quantity_value then raise exception 'OUT_OF_STOCK' using errcode='22023'; end if;
   unit_value:=pr.medium_price; update public.wood_products set medium_stock=medium_stock-quantity_value where slug=pr.slug;
  else
   if pr.large_stock<quantity_value then raise exception 'OUT_OF_STOCK' using errcode='22023'; end if;
   unit_value:=pr.large_price; update public.wood_products set large_stock=large_stock-quantity_value where slug=pr.slug;
  end if;
  unit_value:=unit_value+case when gift_value then cfg.gift_price else 0 end+case when back_value<>'' then cfg.engraving_price else 0 end;
  subtotal_value:=subtotal_value+quantity_value*unit_value;
  records:=records||jsonb_build_array(jsonb_build_object('slug',pr.slug,'title',pr.title,'size',size_value,'engraving',engraving_value,'gift',gift_value,'back',back_value,'qty',quantity_value,'price',unit_value));
 end loop;
 if p_expected_total is null or p_expected_total<>subtotal_value+cfg.shipping_fee then raise exception 'PRICE_CHANGED' using errcode='22023'; end if;
 insert into public.wood_orders(request_id,customer_name,phone,governorate,address,subtotal,shipping_fee,total) values(p_request,btrim(p_name),p_phone,btrim(p_governorate),btrim(p_address),subtotal_value,cfg.shipping_fee,subtotal_value+cfg.shipping_fee) returning id,tracking_token into oid,tok;
 for item in select value from jsonb_array_elements(records) loop
  insert into public.wood_order_items(order_id,product_slug,product_title,size,engraving,gift_box,back_engraving,quantity,unit_price) values(oid,item->>'slug',item->>'title',item->>'size',item->>'engraving',(item->>'gift')::boolean,item->>'back',(item->>'qty')::integer,(item->>'price')::integer);
 end loop;
 return jsonb_build_object('id',oid,'tracking_token',tok,'total',subtotal_value+cfg.shipping_fee,'status','pending');
end;
$$;
revoke all on function public.wood_checkout(uuid,text,text,text,text,jsonb,integer) from public,anon,authenticated;
grant execute on function public.wood_checkout(uuid,text,text,text,text,jsonb,integer) to service_role;
-- Admin roles are assigned through trusted app_metadata, never user_metadata.
grant select on public.wood_orders,public.wood_order_items to authenticated;
grant update(status) on public.wood_orders to authenticated;
grant update(title,description,active,medium_price,large_price,medium_stock,large_stock) on public.wood_products to authenticated;
grant update(checkout_enabled,gift_price,engraving_price,shipping_fee) on public.wood_store_settings to authenticated;
create policy wood_admin_orders_read on public.wood_orders for select to authenticated using((select auth.jwt()->'app_metadata'->>'weyvo_role')='admin');
create policy wood_admin_items_read on public.wood_order_items for select to authenticated using((select auth.jwt()->'app_metadata'->>'weyvo_role')='admin');
create policy wood_admin_orders_update on public.wood_orders for update to authenticated using((select auth.jwt()->'app_metadata'->>'weyvo_role')='admin') with check((select auth.jwt()->'app_metadata'->>'weyvo_role')='admin');
create policy wood_admin_products_read on public.wood_products for select to authenticated using((select auth.jwt()->'app_metadata'->>'weyvo_role')='admin');
create policy wood_admin_products_update on public.wood_products for update to authenticated using((select auth.jwt()->'app_metadata'->>'weyvo_role')='admin') with check((select auth.jwt()->'app_metadata'->>'weyvo_role')='admin');
create policy wood_admin_settings_update on public.wood_store_settings for update to authenticated using((select auth.jwt()->'app_metadata'->>'weyvo_role')='admin') with check((select auth.jwt()->'app_metadata'->>'weyvo_role')='admin');
commit;
