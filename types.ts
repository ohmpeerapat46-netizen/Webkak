export type Product = { id: string; name: string; slug: string; description: string; version: string; download_url: string; image_url: string; active: boolean };
export type Plan = { id: string; product_id: string; name: string; duration_days: number; price: number; max_devices: number };
export type License = { id: string; user_id: string; product_id: string; plan_id: string; license_key: string; status: string; starts_at: string | null; expires_at: string | null; max_devices: number; created_at: string };
