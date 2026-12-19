-- Go-live step 3 (Dec 19 2026, the owner's choice): remove the three starter promo codes that came
-- with the first database set-up, WELCOME10, SILVER5 and GOLD25, and the test uses made of them.
-- Run in the Supabase SQL Editor after migration 015. Safe to run twice: a second run removes nothing.
delete from public.promo_redemptions
where promo_id in (select id from public.promo_codes where code in ('WELCOME10', 'SILVER5', 'GOLD25'));
delete from public.promo_codes where code in ('WELCOME10', 'SILVER5', 'GOLD25');

-- Check: what is left.
select (select count(*) from public.promo_codes) as promo_codes,
       (select count(*) from public.promo_redemptions) as promo_uses;
