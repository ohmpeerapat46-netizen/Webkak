# Premium Software Rental Platform

ระบบเว็บไซต์เช่าโปรแกรมแบบ License Key พร้อม Wallet, ระบบเติมเงินที่ Admin ตรวจสอบ, เช่าแพ็กเกจ, ตรวจสอบวันหมดอายุ, ผูกอุปกรณ์ และหน้า Admin

## เทคโนโลยี
- Next.js 14 + TypeScript
- Supabase Auth + PostgreSQL
- Supabase Row Level Security (RLS)
- SQL RPC สำหรับธุรกรรมสำคัญ

## 1) เตรียมระบบ
1. สร้างโปรเจกต์ที่ https://supabase.com
2. เปิดเมนู SQL Editor แล้วรันไฟล์ `supabase/schema.sql` ทั้งไฟล์
3. เปิด Project Settings → API แล้วคัดลอก Project URL, anon key และ service_role key
4. คัดลอก `.env.example` เป็น `.env.local` แล้วใส่ค่าจริง

> ห้ามนำ `SUPABASE_SERVICE_ROLE_KEY` ไปใส่ในตัวแปร `NEXT_PUBLIC_*` หรือส่งให้ browser เด็ดขาด

## 2) ติดตั้งและรัน
```bash
npm install
npm run dev
```
เปิด http://localhost:3000

## 3) สร้างบัญชี Admin
1. สมัครสมาชิกผ่านหน้า Login
2. ใน Supabase SQL Editor รันคำสั่งนี้ โดยแทน email ด้วยอีเมล Admin:
```sql
update public.profiles
set role = 'admin'
where email = 'admin@example.com';
```
3. ออกจากระบบแล้วเข้าสู่ระบบใหม่

## 4) วิธีทำงานของระบบ
- ลูกค้าสมัครและ Login ด้วย Supabase Auth
- การเติมเงินสร้างคำขอ `pending` และต้องให้ Admin อนุมัติ
- การเช่าใช้ SQL RPC `rent_plan` ซึ่งหัก Wallet และสร้าง License ใน transaction เดียว
- License เริ่มนับเวลาตั้งแต่เปิดใช้งานครั้งแรก (first activation)
- API ตรวจสอบ License อ่านเวลาจาก PostgreSQL server ไม่เชื่อเวลาจากเครื่องลูกค้า
- HWID เป็นตัวระบุอุปกรณ์ที่แอปของคุณส่งมา ไม่ใช่การป้องกันการแก้ไขโปรแกรมแบบสมบูรณ์

## 5) การเติมเงิน
ในเวอร์ชันเริ่มต้นนี้เป็นระบบแนบหลักฐาน/แจ้งรายการและให้ Admin อนุมัติยอดเงินด้วยตนเอง ยังไม่ได้เชื่อม Payment Gateway หรือ PromptPay อัตโนมัติ ต้องเพิ่มผู้ให้บริการและตรวจสอบ webhook ก่อนเปิดรับเงินจริง

## 6) เชื่อมโปรแกรม Windows
โปรแกรมที่เช่าต้องเรียก API ตรวจสอบ License จาก backend ของคุณเอง และต้องตรวจสอบผลทุกครั้งที่เริ่มโปรแกรม/ตามช่วงเวลาที่เหมาะสม ตัวอย่าง:
```http
POST /api/license/verify
Content-Type: application/json

{
  "licenseKey": "XXXX-XXXX-XXXX-XXXX",
  "productSlug": "my-tool",
  "deviceId": "YOUR-APP-GENERATED-DEVICE-ID"
}
```
อย่าฝังคีย์ service role หรือ secret ฝั่งเซิร์ฟเวอร์ไว้ในไฟล์ EXE

## 7) Production checklist
- ตั้งค่า Auth email confirmation และ SMTP
- เพิ่ม CAPTCHA / rate limit ที่ reverse proxy หรือ API gateway
- เปิด backup ของฐานข้อมูล
- ตั้งค่าโดเมนและ HTTPS
- เปลี่ยนข้อความ/โลโก้/ช่องทางชำระเงินให้เป็นของคุณ
- ทดสอบ RLS ด้วยบัญชี User 2 บัญชี
- ตรวจสอบกฎหมาย/เงื่อนไขการให้เช่าและนโยบายคืนเงิน
