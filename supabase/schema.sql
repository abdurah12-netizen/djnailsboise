-- DJ Nails: database for booking requests, hours, photos and reviews.
--
-- Paste this whole file into Supabase > SQL Editor > New query, then press Run.
-- It is safe to run again: it only creates what is missing and refreshes the rules.
-- It never deletes bookings, reviews or photos.
--
-- Who can do what (row-level security):
--   * The public (anyone on the website) may
--       - request a booking (always arrives as "pending"),
--       - leave a review (always arrives as "pending"),
--       - read the weekly hours, approved reviews and visible photos,
--       - see which times are taken, only through busy_slots(), which returns date and time and nothing else.
--   * Admins (DJ, listed in public.admins) may do everything.
--   * Nobody else can read bookings, so client names, phones and emails stay private.

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

-- DJ's login. Add her once with (see README):
--   insert into public.admins (user_id) values ('<her user id>');
create table if not exists public.admins (
  user_id uuid primary key references auth.users (id) on delete cascade
);

-- Weekly hours. One row per open weekday (0 = Sunday ... 6 = Saturday). No row = closed that day.
create table if not exists public.availability (
  weekday      smallint primary key check (weekday between 0 and 6),
  start_time   time not null,
  end_time     time not null,
  slot_minutes smallint not null default 60 check (slot_minutes between 15 and 240),
  check (end_time > start_time)
);

-- Days off and one-off blocks. No start/end time = the whole day.
create table if not exists public.blocked_times (
  id         uuid primary key default gen_random_uuid(),
  day        date not null,
  start_time time,
  end_time   time,
  reason     text check (reason is null or char_length(reason) <= 120),
  created_at timestamptz not null default now(),
  check ((start_time is null and end_time is null) or (start_time is not null and end_time is not null and end_time > start_time))
);

create table if not exists public.bookings (
  id           uuid primary key default gen_random_uuid(),
  created_at   timestamptz not null default now(),
  client_name  text not null check (char_length(btrim(client_name)) between 1 and 80),
  client_phone text not null check (char_length(client_phone) <= 25 and regexp_replace(client_phone, '\D', '', 'g') ~ '^1?[2-9][0-9]{9}$'),
  client_email text check (client_email is null or (char_length(client_email) <= 120 and client_email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$')),
  service      text not null check (char_length(btrim(service)) between 1 and 200),
  date         date not null,
  start_time   time not null,
  notes        text check (notes is null or char_length(notes) <= 500),
  status       text not null default 'pending' check (status in ('pending', 'approved', 'declined', 'cancelled')),
  decided_at   timestamptz
);

-- The same slot can't be requested or booked twice while a request is pending or approved.
create unique index if not exists bookings_one_per_slot
  on public.bookings (date, start_time) where status in ('pending', 'approved');
create index if not exists bookings_by_date on public.bookings (date, start_time);

create table if not exists public.reviews (
  id         uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  name       text not null check (char_length(btrim(name)) between 1 and 60),
  text       text not null check (char_length(btrim(text)) between 1 and 800),
  rating     smallint not null default 5 check (rating between 1 and 5),
  status     text not null default 'pending' check (status in ('pending', 'approved', 'hidden')),
  source     text not null default 'client' check (source in ('client', 'dj'))
);

create table if not exists public.photos (
  id         uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  path       text not null unique check (char_length(path) <= 200),
  caption    text check (caption is null or char_length(caption) <= 140),
  sort_order integer not null default 0,
  visible    boolean not null default true
);

-- ---------------------------------------------------------------------------
-- Helper functions
-- ---------------------------------------------------------------------------

-- True when the signed-in user is DJ (listed in admins).
create or replace function public.is_admin()
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (select 1 from public.admins where user_id = auth.uid());
$$;

-- Today and now in the studio's time zone (the database clock is UTC).
create or replace function public.studio_now()
returns timestamp
language sql stable
as $$ select (now() at time zone 'America/Boise'); $$;

-- Is this time inside DJ's hours, in the booking window, and not blocked?
-- Used to check public booking requests. Taken slots are handled by the unique index.
create or replace function public.slot_is_open(p_date date, p_time time)
returns boolean
language sql stable security definer set search_path = public
as $$
  select
    p_date >= studio_now()::date
    and p_date <= studio_now()::date + 60
    and (p_date > studio_now()::date or p_time > studio_now()::time)
    and exists (
      select 1 from public.availability a
      where a.weekday = extract(dow from p_date)::smallint
        and p_time >= a.start_time
        and p_time + make_interval(mins => a.slot_minutes) <= a.end_time
        -- only slot start times (e.g. 10:00, 11:00), so requests can't overlap a neighbour
        and (extract(epoch from (p_time - a.start_time))::int % (a.slot_minutes * 60)) = 0
    )
    and not exists (
      select 1 from public.blocked_times b
      where b.day = p_date
        and (b.start_time is null or (p_time >= b.start_time and p_time < b.end_time))
    );
$$;

-- Busy times for the public calendar: date and time only, never who booked.
-- Booked slots come back with busy_to = busy_from; blocks come back as a range
-- (a whole-day block is 00:00 to 23:59:59).
create or replace function public.busy_slots(p_from date, p_to date)
returns table (busy_date date, busy_from time, busy_to time)
language sql stable security definer set search_path = public
as $$
  select b.date, b.start_time, b.start_time
  from public.bookings b
  where b.status in ('pending', 'approved')
    and b.date between p_from and least(p_to, p_from + 70)
  union all
  select t.day, coalesce(t.start_time, time '00:00'), coalesce(t.end_time, time '23:59:59')
  from public.blocked_times t
  where t.day between p_from and least(p_to, p_from + 70)
  order by 1, 2;
$$;

-- ---------------------------------------------------------------------------
-- Triggers: abuse limits and bookkeeping
-- ---------------------------------------------------------------------------

create or replace function public.bookings_before_insert()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
  new.created_at := now();
  if not public.is_admin() then
    new.status := 'pending';
    new.decided_at := null;
    new.client_name := btrim(new.client_name);
    new.client_email := nullif(btrim(coalesce(new.client_email, '')), '');
    new.notes := nullif(btrim(coalesce(new.notes, '')), '');
    -- At most 3 open requests per phone number.
    if (select count(*) from public.bookings b
        where regexp_replace(b.client_phone, '\D', '', 'g') = regexp_replace(new.client_phone, '\D', '', 'g')
          and b.status = 'pending' and b.date >= studio_now()::date) >= 3 then
      raise exception 'too_many_requests' using errcode = 'P0001';
    end if;
    -- At most 30 new requests an hour overall (stops a flood of fake requests).
    if (select count(*) from public.bookings b where b.created_at > now() - interval '1 hour') >= 30 then
      raise exception 'too_many_requests' using errcode = 'P0001';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists bookings_before_insert on public.bookings;
create trigger bookings_before_insert before insert on public.bookings
  for each row execute function public.bookings_before_insert();

create or replace function public.bookings_before_update()
returns trigger
language plpgsql
as $$
begin
  if new.status is distinct from old.status then
    new.decided_at := now();
  end if;
  return new;
end;
$$;

drop trigger if exists bookings_before_update on public.bookings;
create trigger bookings_before_update before update on public.bookings
  for each row execute function public.bookings_before_update();

-- =====================  HOOK: automatic confirmation (NOT WIRED UP)  =====================
-- Today DJ texts the client herself from the dashboard (free, from her own phone).
-- Later, when the owner sets up an email or SMS provider, put the call here. For example,
-- with a Supabase Edge Function named "notify-booking" and the pg_net extension:
--
--   perform net.http_post(
--     url     := 'https://<project-ref>.supabase.co/functions/v1/notify-booking',
--     headers := jsonb_build_object('Content-Type', 'application/json',
--                                   'Authorization', 'Bearer ' || '<read from Supabase Vault, never paste a key here>'),
--     body    := jsonb_build_object('booking_id', new.id, 'status', new.status)
--   );
--
-- The provider's API key must live in the Edge Function's secrets, never in this file or the website.
create or replace function public.booking_decision_hook()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
  -- if new.status = 'approved' then ... send "approved, thank you for booking with DJ" ... end if;
  return new;
end;
$$;

drop trigger if exists booking_decision_hook on public.bookings;
create trigger booking_decision_hook after update of status on public.bookings
  for each row when (new.status is distinct from old.status)
  execute function public.booking_decision_hook();
-- ==========================================================================================

create or replace function public.reviews_before_insert()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
  new.created_at := now();
  if not public.is_admin() then
    new.status := 'pending';
    new.source := 'client';
    new.name := btrim(new.name);
    new.text := btrim(new.text);
    if (select count(*) from public.reviews r where r.created_at > now() - interval '1 hour' and r.source = 'client') >= 20 then
      raise exception 'too_many_requests' using errcode = 'P0001';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists reviews_before_insert on public.reviews;
create trigger reviews_before_insert before insert on public.reviews
  for each row execute function public.reviews_before_insert();

-- ---------------------------------------------------------------------------
-- Privileges (what each role may touch at all; RLS below narrows it to rows)
-- ---------------------------------------------------------------------------

grant usage on schema public to anon, authenticated;

revoke all on public.admins, public.availability, public.blocked_times,
              public.bookings, public.reviews, public.photos from anon;
grant select on public.availability, public.photos to anon;
grant select on public.reviews to anon;
grant insert (name, text, rating) on public.reviews to anon;
grant insert (client_name, client_phone, client_email, service, "date", start_time, notes) on public.bookings to anon;

grant select on public.admins to authenticated;
grant select, insert, update, delete on public.availability, public.blocked_times,
      public.bookings, public.reviews, public.photos to authenticated;

revoke all on function public.busy_slots(date, date) from public;
revoke all on function public.slot_is_open(date, time) from public;
grant execute on function public.busy_slots(date, date) to anon, authenticated;
grant execute on function public.slot_is_open(date, time) to anon, authenticated;
grant execute on function public.is_admin() to anon, authenticated;

-- ---------------------------------------------------------------------------
-- Row-level security
-- ---------------------------------------------------------------------------

alter table public.admins        enable row level security;
alter table public.availability  enable row level security;
alter table public.blocked_times enable row level security;
alter table public.bookings      enable row level security;
alter table public.reviews       enable row level security;
alter table public.photos        enable row level security;

-- admins: you can only see whether you yourself are an admin. Rows are added in the SQL editor.
drop policy if exists "see own admin row" on public.admins;
create policy "see own admin row" on public.admins
  for select to authenticated using (user_id = auth.uid());

-- availability
drop policy if exists "public reads hours" on public.availability;
create policy "public reads hours" on public.availability
  for select to anon, authenticated using (true);
drop policy if exists "admin manages hours" on public.availability;
create policy "admin manages hours" on public.availability
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- blocked_times: admin only (the public sees them only as busy times through busy_slots)
drop policy if exists "admin manages blocks" on public.blocked_times;
create policy "admin manages blocks" on public.blocked_times
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- bookings: the public may only add a pending request for an open slot; only the admin can read
drop policy if exists "public requests a booking" on public.bookings;
create policy "public requests a booking" on public.bookings
  for insert to anon, authenticated
  with check (status = 'pending' and decided_at is null and public.slot_is_open("date", start_time));
drop policy if exists "admin manages bookings" on public.bookings;
create policy "admin manages bookings" on public.bookings
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- reviews
drop policy if exists "public reads approved reviews" on public.reviews;
create policy "public reads approved reviews" on public.reviews
  for select to anon, authenticated using (status = 'approved');
drop policy if exists "public leaves a review" on public.reviews;
create policy "public leaves a review" on public.reviews
  for insert to anon, authenticated with check (status = 'pending' and source = 'client');
drop policy if exists "admin manages reviews" on public.reviews;
create policy "admin manages reviews" on public.reviews
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- photos
drop policy if exists "public sees visible photos" on public.photos;
create policy "public sees visible photos" on public.photos
  for select to anon, authenticated using (visible);
drop policy if exists "admin manages photos" on public.photos;
create policy "admin manages photos" on public.photos
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- ---------------------------------------------------------------------------
-- Storage: public bucket "photos" (anyone can view a photo by its link; only DJ can upload)
-- ---------------------------------------------------------------------------

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('photos', 'photos', true, 5242880, array['image/jpeg'])
on conflict (id) do update
  set public = true, file_size_limit = 5242880, allowed_mime_types = array['image/jpeg'];

drop policy if exists "dj photos select" on storage.objects;
create policy "dj photos select" on storage.objects
  for select to authenticated using (bucket_id = 'photos' and public.is_admin());
drop policy if exists "dj photos insert" on storage.objects;
create policy "dj photos insert" on storage.objects
  for insert to authenticated with check (bucket_id = 'photos' and public.is_admin());
drop policy if exists "dj photos update" on storage.objects;
create policy "dj photos update" on storage.objects
  for update to authenticated using (bucket_id = 'photos' and public.is_admin());
drop policy if exists "dj photos delete" on storage.objects;
create policy "dj photos delete" on storage.objects
  for delete to authenticated using (bucket_id = 'photos' and public.is_admin());
