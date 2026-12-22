-- DJ Nails: push notifications to the admins' phones for new booking requests and new client reviews.
--
-- Run AFTER schema.sql (it uses public.is_admin(), public.bookings and public.reviews).
-- Paste this whole file into Supabase > SQL Editor > New query, then press Run.
-- It is safe to run again: it only creates what is missing and refreshes the rules and triggers.
--
-- How it works:
--   1. On the dashboard, an admin turns on notifications. The phone's push subscription is saved in
--      push_subscriptions (only the admin who saved a row can see or delete it).
--   2. When a client sends a booking request (or a client review), a trigger asks pg_net to POST
--      {"kind": "booking" | "review", "id": "<row id>"} to the Edge Function "notify". Nothing else is sent:
--      no names, phones or emails leave the database here.
--   3. The function (supabase/functions/notify) reads the row with the service-role key and sends the push.
--
-- The function URL and the shared secret come from Supabase Vault (never from this file):
--   select vault.create_secret('https://<project-ref>.supabase.co/functions/v1/notify', 'notify_url');
--   select vault.create_secret('<long random secret>', 'notify_secret');
-- If either is missing, or pg_net or Vault fails, the trigger does nothing and the insert still goes through.

create extension if not exists pg_net;

-- ---------------------------------------------------------------------------
-- Table
-- ---------------------------------------------------------------------------

create table if not exists public.push_subscriptions (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null default auth.uid() references auth.users (id) on delete cascade,
  endpoint   text not null unique check (char_length(endpoint) <= 1000 and endpoint like 'https://%'),
  p256dh     text not null check (char_length(p256dh) between 1 and 200),
  auth       text not null check (char_length(auth) between 1 and 100),
  user_agent text check (user_agent is null or char_length(user_agent) <= 400),
  created_at timestamptz not null default now()
);
create index if not exists push_subscriptions_by_user on public.push_subscriptions (user_id);

-- Privileges: the public has none. Admins may add, read and remove (no update: turn off and on again instead).
revoke all on public.push_subscriptions from anon, authenticated;
grant select, insert, delete on public.push_subscriptions to authenticated;

alter table public.push_subscriptions enable row level security;

drop policy if exists "admin reads own push subscriptions" on public.push_subscriptions;
create policy "admin reads own push subscriptions" on public.push_subscriptions
  for select to authenticated using (user_id = auth.uid() and public.is_admin());
drop policy if exists "admin adds own push subscription" on public.push_subscriptions;
create policy "admin adds own push subscription" on public.push_subscriptions
  for insert to authenticated with check (user_id = auth.uid() and public.is_admin());
drop policy if exists "admin removes own push subscription" on public.push_subscriptions;
create policy "admin removes own push subscription" on public.push_subscriptions
  for delete to authenticated using (user_id = auth.uid() and public.is_admin());

-- ---------------------------------------------------------------------------
-- Trigger: tell the Edge Function about a new booking request or client review
-- ---------------------------------------------------------------------------

create or replace function public.notify_admins()
returns trigger
language plpgsql security definer set search_path = public
as $$
declare
  v_url    text;
  v_secret text;
begin
  -- Anything that goes wrong here (no Vault secrets, no pg_net, bad URL) must never block the insert.
  begin
    select decrypted_secret into v_url    from vault.decrypted_secrets where name = 'notify_url'    limit 1;
    select decrypted_secret into v_secret from vault.decrypted_secrets where name = 'notify_secret' limit 1;
    if coalesce(btrim(v_url), '') = '' or coalesce(btrim(v_secret), '') = '' then
      return null;
    end if;
    -- pg_net queues the request and sends it after the insert commits (nothing is sent if it rolls back).
    perform net.http_post(
      url     := btrim(v_url),
      body    := jsonb_build_object('kind', tg_argv[0], 'id', new.id),
      headers := jsonb_build_object('Content-Type', 'application/json', 'x-notify-secret', btrim(v_secret)),
      timeout_milliseconds := 5000
    );
  exception when others then
    raise warning 'notify_admins (%): %', tg_argv[0], sqlerrm;
  end;
  return null;
end;
$$;

revoke all on function public.notify_admins() from public, anon, authenticated;

drop trigger if exists bookings_notify_admins on public.bookings;
create trigger bookings_notify_admins after insert on public.bookings
  for each row when (new.status = 'pending')
  execute function public.notify_admins('booking');

drop trigger if exists reviews_notify_admins on public.reviews;
create trigger reviews_notify_admins after insert on public.reviews
  for each row when (new.source = 'client')
  execute function public.notify_admins('review');

-- ---------------------------------------------------------------------------
-- The Edge Function reads with the service role. Newer Supabase projects don't grant it table access by
-- default, so grant only what "notify" needs (read the row and the admin list, prune dead subscriptions).
-- ---------------------------------------------------------------------------
grant usage on schema public to service_role;
grant select on public.bookings, public.reviews, public.admins to service_role;
grant select, delete on public.push_subscriptions to service_role;
