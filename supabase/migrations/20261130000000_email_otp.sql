-- SaadChat: tables used by the Edge Functions (email code login + rate limits).
-- Run this once in Supabase > SQL Editor (or: supabase db push).
-- Row Level Security is ON with NO policies, so the app (anon key) can never read
-- these tables. Only the Edge Functions (service role) can.

create table if not exists public.email_otps (
  email_norm  text primary key,
  code_hash   text        not null,
  expires_at  timestamptz not null,
  attempts    integer     not null default 0,
  created_at  timestamptz not null default now()
);

create table if not exists public.rate_events (
  id          bigint generated always as identity primary key,
  key         text        not null,
  created_at  timestamptz not null default now()
);

create index if not exists rate_events_key_time on public.rate_events (key, created_at desc);

alter table public.email_otps  enable row level security;
alter table public.rate_events enable row level security;
