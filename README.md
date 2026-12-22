# DJ Nails Boise

The website for DJ Nails, a nail studio in Garden City, Boise: <https://djnailsboise.com>.

- `index.html`: the public site (services, gallery, reviews, online booking, text-to-book form).
- `admin.html`: DJ's private dashboard (not linked from the site, and hidden from search engines).
- `config.js`: the Supabase address and public key. **Both are empty until the owner finishes the setup below.**
  While they are empty, the site works exactly as before: the text-to-book form and the built-in photos.
- `js/store.js`: the code both pages use to talk to Supabase (or to the demo data).
- `supabase/schema.sql`: the database, its security rules and the photo storage.

GitHub Pages serves the `main` branch, so anything merged into `main` goes live.

## Online booking and DJ's dashboard

### What it does

- Clients pick a service, a day (up to 6 weeks ahead) and an open time, then leave their name and mobile number.
  They see "Request sent. DJ will confirm by text."
- DJ sees each request in her dashboard and taps **Approve** or **Decline**. Approve writes the confirmation text
  for her ("Hi Maya! Your … appointment with DJ Nails on … is confirmed. Thank you for booking with DJ! …") and
  opens Messages so she can send it from her own phone, for free.
- DJ sets her weekly hours and days off, uploads photos for the gallery, and approves reviews.
- Nothing is paid online, and no text or email is sent automatically (see "Automatic texts later" below).

Privacy: client names, phone numbers and emails can only be read by DJ when she is signed in. The public site can
only see which times are taken (never who took them), approved reviews, visible photos and the weekly hours.

### Setup (for the owner, about 15 minutes)

1. **Create the Supabase project.** Sign in at <https://supabase.com>, choose **New project**, pick the free plan,
   name it `djnails`, choose the region closest to Boise (West US), and set a database password. Keep that
   password in your password manager; the site doesn't need it.
2. **Turn off public sign-ups.** In the project, go to **Authentication → Sign In / Providers** and switch off
   **Allow new users to sign up**. Leave the **Email** provider on. Only DJ will have a login.
3. **Create the database.** Go to **SQL Editor → New query**, paste the whole of `supabase/schema.sql`, and press
   **Run**. It should say "Success. No rows returned". You can run it again any time; it never deletes data.
4. **Create DJ's login.** Go to **Authentication → Users → Add user → Create new user**. Enter DJ's email and a
   strong password, and tick **Auto Confirm User**. Give DJ the password in person or through your password
   manager, never by text.
5. **Make her the admin.** Back in **SQL Editor → New query**, run this with her email:

   ```sql
   insert into public.admins (user_id)
   select id from auth.users where email = 'dj@her-email.com'
   on conflict do nothing;
   ```

   It should say "1 row" (or "0 rows" if she was already added).
6. **Connect the site.** Go to **Project Settings → API** (called **API Keys** / **Data API** in newer layouts) and
   copy the **Project URL** and the **anon public** key (newer projects call it the **publishable** key, starting
   `sb_publishable_`). Paste them into `config.js`:

   ```js
   window.DJ_CONFIG = {
     SUPABASE_URL: 'https://abcdefghijklmnop.supabase.co',
     SUPABASE_ANON_KEY: 'eyJhbGciOi...'
   };
   ```

   The anon / publishable key is meant to be public: the rules in `schema.sql` protect the data.
   **Never** paste the `service_role` or **secret** key, or any email or SMS provider key, into `config.js` or
   anywhere in this repo.
7. **Set the site address.** In **Authentication → URL Configuration**, set **Site URL** to
   `https://djnailsboise.com`.
8. **Go live.** Commit `config.js` on a branch and merge it into `main`. The booking calendar stays on
   "Online booking opens soon" until DJ saves her hours (next section), so nothing half-finished shows.
9. **Test it.** Open <https://djnailsboise.com/admin.html>, sign in as DJ, save some hours, then request a time on
   the site with your own phone number. It should appear under **Requests**. Decline it when you're done.

If DJ forgets her password: in **Authentication → Users**, delete her user, create it again (step 4) and run step 5
again. Her bookings, photos and reviews are not affected.

### How DJ uses the dashboard

Open **djnailsboise.com/admin.html** in Safari on your iPhone and sign in. Tip: tap **Share → Add to Home
Screen** so it opens like an app. You stay signed in until you tap **Sign out**.

- **Requests**: new requests, soonest first, with the service, day, time, name, phone and notes.
  - **Approve**: the request is confirmed and the time stays taken. A message appears with the confirmation text;
    tap **Open Messages**, then **Send**. Then tap **Done**.
  - **Decline**: choose "Decline and send a kind text" (it writes a polite note asking for another day) or
    "Decline without a text". The time opens up again on the site.
  - Tap a phone number to call the client.
- **Calendar**: your confirmed appointments, day by day. **Cancel appointment** frees the time and can write a
  cancellation text for you.
- **Hours**: tick the days you work and set opening time, closing time and how long each slot is (for example
  1 h or 1 h 30). Tap **Save hours**. Clients can only request times inside these hours.
  Under **Days off and blocked times**, add a whole day off or a few hours (for example a dentist appointment).
- **Photos**: **Add photos from your camera roll** (you can pick several). They are shrunk automatically before
  uploading. Add a caption, use ↑ ↓ to change the order, **Hide** to take one off the site without deleting it,
  or ✕ to delete. Until you add your first photo, the site shows its built-in photos.
- **Reviews**: reviews from clients wait here until you **Approve** them; **Hide** keeps one off the site.
  Under **Add a testimonial** you can add kind words a client sent you by text or DM.

### The dashboard as an app, with notifications

At the bottom of **Requests**, under **This phone** (the bell at the top jumps there):

- **Install app**: on Android (Chrome) tap **Install app**. On iPhone, in Safari, tap Share, then
  **Add to Home Screen**. The app opens straight to Requests.
- **Turn on notifications**: each phone turns it on for itself. New booking requests show up as
  "New booking request: service, day and time", and new client reviews as "New review to approve". Tapping one opens
  the right tab. On iPhone this only works in the Home Screen app (iOS 16.4 or later). Signing out turns
  notifications off on that phone.

How it fits together:
- `manifest.webmanifest` is linked only from `admin.html`. The logo (`logo.svg`, `logo-mark.svg`), the favicon
  (`favicon.svg`, `favicon.ico`) and the icons in `icons/` are all made by `ops/tools/make_brand.py`.
  `index.html` links the favicon and the apple-touch-icon, but not the manifest.
- `sw.js` shows notifications and a tiny offline page (`offline.html`). It caches no data and never touches
  Supabase or the public page.
- `supabase/push.sql` adds the `push_subscriptions` table and the triggers. They call the Edge Function
  `supabase/functions/notify` with only the row id.
- The function reads the row and sends the push. Pushes never include a client's phone or email.

One-time setup (VAPID keys, Vault secrets, function secrets and deploy) is in Grant's report of 2026-12-22, under
"Needs owner". Make keys with `python -I ops/tools/make_vapid_keys.py`. Only the **public** key goes in
`config.js`; the private key goes only in the Edge Function secrets.

### Try it without Supabase (demo mode)

Add `?demo=1` to either page, for example `index.html?demo=1` or `admin.html?demo=1` (any email and password
works). It uses sample slots, bookings, photos and reviews kept in memory; nothing is saved and nothing is sent.

`ops/tools/shots.ps1` takes screenshots of the demo with headless Edge (no Node needed):

```powershell
powershell -ExecutionPolicy Bypass -Command "& .\ops\tools\shots.ps1 -Widths 500,1200"
```

### Automatic texts later

Right now DJ sends every confirmation from her own phone. When the owner chooses an email or SMS provider, the
hook is ready in `supabase/schema.sql`: the `booking_decision_hook()` trigger runs whenever a booking is approved,
declined or cancelled, and has a commented example that calls a Supabase Edge Function. The provider's key goes in
the Edge Function's secrets in Supabase, never in this repo.

### Built-in safety limits

- Requests can only be made for open times inside DJ's hours, up to 60 days ahead, and the same time can't be
  requested twice while a request is pending or approved.
- Names, notes and reviews have length limits; phone numbers must be valid 10-digit US numbers.
- At most 3 open requests per phone number, 30 new requests an hour, and 20 new reviews an hour.
- New reviews always arrive hidden until DJ approves them.
