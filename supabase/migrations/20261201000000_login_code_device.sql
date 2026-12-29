-- Phase 5: remember which "login request" (shown on the already logged-in phone) belongs to a code.
-- Run once in Supabase > SQL Editor (or: supabase db push).
alter table public.email_otps add column if not exists request_path text;
