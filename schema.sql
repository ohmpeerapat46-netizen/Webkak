create extension if not exists pgcrypto;

create type public.account_role as enum ('user', 'admin');
create type public.license_status as enum ('unused', 'active', 'expired', 'suspended', 'revoked');
create type public.request_status as enum ('pending', 'approved', 'rejected');

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text not null,
  username text not null unique,
  role public.account_role not null default 'user',
  wallet_balance numeric(12,2) not null default 0 check (wallet_balance >= 0),
  created_at timestamptz not null default now()
);

create table public.products (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  slug text not null unique,
  description text not null default '',
  version text not null default '1.0.0',
  download_url text not null default '',
  image_url text not null default '',
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table public.plans (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.products(id) on delete cascade,
  name text not null,
  duration_days integer not null check (duration_days > 0),
  price numeric(12,2) not null check (price >= 0),
  max_devices integer not null default 1 check (max_devices > 0),
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table public.licenses (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  product_id uuid not null references public.products(id),
  plan_id uuid not null references public.plans(id),
  license_key text not null unique,
  status public.license_status not null default 'unused',
  starts_at timestamptz,
  expires_at timestamptz,
  max_devices integer not null default 1,
  created_at timestamptz not null default now()
);

create table public.activations (
  id uuid primary key default gen_random_uuid(),
  license_id uuid not null references public.licenses(id) on delete cascade,
  device_id text not null,
  device_label text not null default 'Unknown device',
  activated_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now(),
  unique (license_id, device_id)
);

create table public.topup_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  amount numeric(12,2) not null check (amount > 0),
  payment_reference text not null,
  proof_url text not null default '',
  status public.request_status not null default 'pending',
  reviewed_by uuid references public.profiles(id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);

create table public.wallet_transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  amount numeric(12,2) not null,
  kind text not null check (kind in ('topup', 'rental', 'admin_adjustment', 'refund')),
  reference_id uuid,
  note text not null default '',
  created_at timestamptz not null default now()
);

create table public.rental_history (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  license_id uuid not null references public.licenses(id),
  amount numeric(12,2) not null,
  created_at timestamptz not null default now()
);

create table public.announcements (
  id uuid primary key default gen_random_uuid(),
  message text not null,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create index licenses_user_idx on public.licenses(user_id);
create index topup_status_idx on public.topup_requests(status);
create index activations_license_idx on public.activations(license_id);

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
declare uname text;
begin
  uname := coalesce(nullif(new.raw_user_meta_data->>'username',''), split_part(new.email,'@',1));
  insert into public.profiles(id,email,username)
  values(new.id,new.email,uname || '_' || substr(new.id::text,1,5));
  return new;
end;
$$;

create trigger on_auth_user_created
after insert on auth.users
for each row execute procedure public.handle_new_user();

create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.profiles where id = auth.uid() and role = 'admin');
$$;

alter table public.profiles enable row level security;
alter table public.products enable row level security;
alter table public.plans enable row level security;
alter table public.licenses enable row level security;
alter table public.activations enable row level security;
alter table public.topup_requests enable row level security;
alter table public.wallet_transactions enable row level security;
alter table public.rental_history enable row level security;
alter table public.announcements enable row level security;

create policy "profiles own or admin read" on public.profiles for select using (id = auth.uid() or public.is_admin());
create policy "profiles own update limited" on public.profiles for update using (id = auth.uid()) with check (id = auth.uid() and role = (select p.role from public.profiles p where p.id = auth.uid()) and wallet_balance = (select p.wallet_balance from public.profiles p where p.id = auth.uid()));
create policy "products public active" on public.products for select using (active or public.is_admin());
create policy "plans public active" on public.plans for select using (active or public.is_admin());
create policy "licenses own read" on public.licenses for select using (user_id = auth.uid() or public.is_admin());
create policy "activations own read" on public.activations for select using (exists(select 1 from public.licenses l where l.id = license_id and (l.user_id = auth.uid() or public.is_admin())));
create policy "topups own read" on public.topup_requests for select using (user_id = auth.uid() or public.is_admin());
create policy "topups own insert" on public.topup_requests for insert with check (user_id = auth.uid() and status = 'pending');
create policy "wallet own read" on public.wallet_transactions for select using (user_id = auth.uid() or public.is_admin());
create policy "rentals own read" on public.rental_history for select using (user_id = auth.uid() or public.is_admin());
create policy "announcements active read" on public.announcements for select using (active or public.is_admin());

-- Admin-only catalog and announcement management.
create policy "admin manage products" on public.products for all using (public.is_admin()) with check (public.is_admin());
create policy "admin manage plans" on public.plans for all using (public.is_admin()) with check (public.is_admin());
create policy "admin manage announcements" on public.announcements for all using (public.is_admin()) with check (public.is_admin());

create or replace function public.rent_plan(p_plan_id uuid)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := auth.uid();
  v_plan public.plans%rowtype;
  v_product public.products%rowtype;
  v_balance numeric(12,2);
  v_license uuid;
  v_key text;
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  select * into v_plan from public.plans where id = p_plan_id and active = true;
  if not found then raise exception 'Plan unavailable'; end if;
  select * into v_product from public.products where id = v_plan.product_id and active = true;
  if not found then raise exception 'Product unavailable'; end if;
  select wallet_balance into v_balance from public.profiles where id = v_user for update;
  if v_balance < v_plan.price then raise exception 'Insufficient wallet balance'; end if;

  update public.profiles set wallet_balance = wallet_balance - v_plan.price where id = v_user;
  insert into public.wallet_transactions(user_id,amount,kind,reference_id,note)
  values(v_user,-v_plan.price,'rental',p_plan_id,'Rental: ' || v_product.name);

  v_key := upper(substr(encode(gen_random_bytes(16),'hex'),1,4) || '-' ||
                 substr(encode(gen_random_bytes(16),'hex'),1,4) || '-' ||
                 substr(encode(gen_random_bytes(16),'hex'),1,4) || '-' ||
                 substr(encode(gen_random_bytes(16),'hex'),1,4));
  insert into public.licenses(user_id,product_id,plan_id,license_key,status,max_devices)
  values(v_user,v_product.id,v_plan.id,v_key,'unused',v_plan.max_devices)
  returning id into v_license;

  insert into public.rental_history(user_id,license_id,amount) values(v_user,v_license,v_plan.price);
  return v_license;
end;
$$;

create or replace function public.approve_topup(p_request_id uuid, p_approve boolean)
returns void language plpgsql security definer set search_path = public as $$
declare r public.topup_requests%rowtype;
begin
  if not public.is_admin() then raise exception 'Admin only'; end if;
  select * into r from public.topup_requests where id = p_request_id for update;
  if not found or r.status <> 'pending' then raise exception 'Request not pending'; end if;
  update public.topup_requests
  set status = case when p_approve then 'approved'::public.request_status else 'rejected'::public.request_status end,
      reviewed_by = auth.uid(), reviewed_at = now()
  where id = p_request_id;
  if p_approve then
    update public.profiles set wallet_balance = wallet_balance + r.amount where id = r.user_id;
    insert into public.wallet_transactions(user_id,amount,kind,reference_id,note)
    values(r.user_id,r.amount,'topup',r.id,'Top-up approved');
  end if;
end;
$$;

create or replace function public.activate_license(p_key text, p_product_slug text, p_device_id text, p_device_label text default 'Unknown device')
returns jsonb language plpgsql security definer set search_path = public as $$
declare l public.licenses%rowtype; p public.products%rowtype; n integer;
begin
  if length(coalesce(p_device_id,'')) < 6 then return jsonb_build_object('valid',false,'reason','Invalid device identifier'); end if;
  select * into l from public.licenses where license_key = upper(trim(p_key)) for update;
  if not found then return jsonb_build_object('valid',false,'reason','License not found'); end if;
  select * into p from public.products where id = l.product_id;
  if p.slug <> p_product_slug then return jsonb_build_object('valid',false,'reason','Product mismatch'); end if;
  if l.status in ('suspended','revoked') then return jsonb_build_object('valid',false,'reason',l.status::text); end if;
  if l.status = 'unused' then
    update public.licenses set status='active', starts_at=now(), expires_at=now() + make_interval(days => (select duration_days from public.plans where id=l.plan_id)) where id=l.id returning * into l;
  end if;
  if l.expires_at <= now() then
    update public.licenses set status='expired' where id=l.id;
    return jsonb_build_object('valid',false,'reason','expired','expiresAt',l.expires_at);
  end if;
  select count(*) into n from public.activations where license_id=l.id;
  if not exists(select 1 from public.activations where license_id=l.id and device_id=p_device_id) then
    if n >= l.max_devices then return jsonb_build_object('valid',false,'reason','device_limit'); end if;
    insert into public.activations(license_id,device_id,device_label) values(l.id,p_device_id,left(p_device_label,100));
  else
    update public.activations set last_seen_at=now() where license_id=l.id and device_id=p_device_id;
  end if;
  return jsonb_build_object('valid',true,'status','active','expiresAt',l.expires_at,'serverTime',now());
end;
$$;

grant execute on function public.rent_plan(uuid) to authenticated;
grant execute on function public.approve_topup(uuid,boolean) to authenticated;
grant execute on function public.activate_license(text,text,text,text) to anon, authenticated;
