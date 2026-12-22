# Brief: DJ's dashboard and booking calendar (Grant), 2026-12-22

## Goal (owner's words, summarised)
1. A login dashboard where DJ can upload pictures of her work and add client testimonials and reviews.
2. A booking calendar on the site:
   - clients see the open slots and request one, with the service, day and time;
   - DJ sees each request (service, day, time and client) and accepts or declines it;
   - once she accepts, the client gets an "approved, thank you for booking with DJ" note.

## Stack (decided by Chillo)
- The static site stays on GitHub Pages.
- Backend: **Supabase**, free plan:
  - Auth: email and password, for DJ only. No public sign-up.
  - Postgres, with row-level security.
  - Storage: a public bucket `photos`.
- Load supabase-js v2 from a CDN with a pinned version, plus an SRI hash if one is available.
- `config.js` holds `SUPABASE_URL` and `SUPABASE_ANON_KEY`, both empty for now because the owner hasn't made the
  account yet.
  - **While they are empty the site must behave exactly as it does today:** the text-to-book form and the static
    gallery.

## Deliverables
1. `supabase/schema.sql`, which can be pasted into the Supabase SQL editor and run more than once without harm:
   - `admins(user_id)`: DJ's auth user id. Instructions on how to add her go in the README.
   - `availability`: weekly hours per weekday (start, end, slot length in minutes, default 60).
   - `blocked_times`: days off and one-off blocks.
   - `bookings`:
     - fields: id, created_at, client_name, client_phone, client_email (optional), service, date, start_time,
       notes, status (pending, approved, declined or cancelled), decided_at;
     - a unique index on (date, start_time) where status is pending or approved, so the same slot can't be
       double-booked.
   - `reviews`: name, text, rating 1–5, status (pending, approved or hidden), source (client or dj), created_at.
   - `photos`: storage path, caption, sort order, visible.
   - **RLS:**
     - The public (anon) role may insert a booking with status pending only, and insert a review with status
       pending only.
     - The public may read approved reviews, visible photos and availability.
     - The public may read busy slots only through a security-definer function `busy_slots(from, to)` that returns
       date and time and nothing else.
     - Admins may do everything.
     - Nobody else may read bookings.
   - Basic abuse limits: text length caps, and a phone format check.
2. **Public site (`index.html`):**
   - Replace the booking section with a calendar: pick a service from the existing `menu` array, then a day (the
     next 6 weeks), then the open slots for that day, then name, phone, optional email and notes.
   - On submit, show "Request sent. DJ will confirm by text."
   - Gallery and reviews: load the visible photos and approved reviews from Supabase, falling back to the current
     static photos.
   - A "Leave a review" form that goes in as pending.
3. **Dashboard: `admin.html`** (not linked from the site; set `noindex`):
   - Sign-in.
   - Requests tab: pending first, showing service, date, time, name, phone and notes, with Approve and Decline
     buttons.
     - **Approve** sets the status, then opens an `sms:` link to the client, prefilled with: "Hi {name}! Your
       {service} appointment with DJ Nails on {day} at {time} is confirmed. Thank you for booking with DJ! See you
       soon. Garden City studio, inside the Face Boutique building."
     - This sends from DJ's own phone for free. Automatic email or text can come later, once the owner sets up a
       provider: leave a clearly marked hook (a database trigger stub or a commented Edge Function), not wired up.
     - Decline: an optional prefilled polite text.
   - Calendar tab: upcoming approved appointments by day.
   - Hours tab: edit the weekly hours and add blocked days.
   - Photos tab: upload from her phone's camera roll, resized in the browser to a long edge of about 1600 px, as
     JPEG; caption, reorder, hide or delete.
   - Reviews tab: approve or hide client reviews; add a testimonial herself.
   - Everything must be easy to use on an iPhone with big tap targets, in the same black, gold and pink style.
4. A `README.md` section: step-by-step setup for the owner (create the Supabase project, run `schema.sql`, create
   DJ's user, add her to admins, paste the URL and anon key into `config.js`), plus how DJ uses the dashboard.
5. A **demo mode** to test without Supabase: `?demo=1` on both pages uses an in-memory fake with sample slots,
   bookings, photos and reviews. Use it for screenshots at 500 px and 1200 px of the calendar, the booking flow,
   the dashboard tabs and the approve flow. Screenshots go in `ops/reports/grant/shots/`.

## Out of scope
- Payments, deposits, paid SMS or email providers, and any account sign-up.
- The service prices are on branch `chillo/new-price-menu` (c76199d). Base your branch on it so the menu matches.

## Git
- Branch `grant/dashboard-booking` from `origin/chillo/new-price-menu`.
- Commit, push, and open a draft PR into `main`. Never merge.
- Finish with your report.
