-- Optional starter catalog. Run after schema.sql.
insert into public.products(name,slug,description,version,download_url)
values
('Demo Utility','demo-utility','ตัวอย่างโปรแกรมสำหรับทดสอบระบบเช่า','1.0.0','')
on conflict (slug) do nothing;

insert into public.plans(product_id,name,duration_days,price,max_devices)
select id,'ทดลอง 1 วัน',1,10,1 from public.products where slug='demo-utility'
and not exists(select 1 from public.plans where product_id=public.products.id and name='ทดลอง 1 วัน');
