# Brief: installable dashboard app with new-booking notifications (Grant), 2026-12-22

The owner approved this. The dashboard (`admin.html`) is live on djnailsboise.com, backed by Supabase project
`dstkieuqlkedmyrxrgkx`. Two admins exist: DJ (Samsung/Android, Chrome) and the owner (iPhone).

## Goal
1. DJ can install the dashboard as an app on her Samsung: home-screen icon, full screen, DJ Nails name and icon.
2. When a client sends a booking request, the phone of each admin who turned notifications on gets a push
   notification: "New booking request: {service}, {day} {time}". Tapping it opens the Requests tab.
3. The same goes for new client reviews waiting for approval (a lower priority; do it only if it's simple).

## Build
- `manifest.webmanifest`:
  - name "DJ Nails Studio", short_name "DJ Nails";
  - start_url `/admin.html#requests`, scope `/`, display standalone, black theme;
  - icons at 192 and 512 px plus a maskable one, generated from the site's look (gold script "DJ" on black, with a
    pink heart is fine). Python with Pillow is fine for generating them; put the generator script in `ops/tools/`.
- Link the manifest **only from admin.html**, not from the public page.
- `sw.js` at the site root:
  - `push` event: show the notification;
  - `notificationclick`: focus or open `/admin.html#requests`;
  - **no caching of data**, and at most a tiny offline page for the shell;
  - never cache Supabase responses.
- In `admin.html`:
  - an "Install app" button, using `beforeinstallprompt` on Android; on iPhone, short "Share, then Add to Home
    Screen" instructions;
  - a "Turn on notifications" toggle per device:
    - it subscribes with the VAPID public key from `config.js` (`VAPID_PUBLIC_KEY`, empty for now) and saves the
      subscription to Supabase;
    - turning it off unsubscribes and deletes the row;
    - if push isn't supported, explain in plain words (on iPhone, notifications only work after Add to Home
      Screen, iOS 16.4 or later).
- SQL, as a new file `supabase/push.sql` that's safe to run more than once:
  - table `push_subscriptions` (id, user_id default auth.uid(), endpoint unique, p256dh, auth, user_agent,
    created_at), with RLS so admins can insert, select and delete only their own rows;
  - a trigger after insert on `bookings` (and on `reviews` where source='client') that calls the Edge Function
    with `pg_net` (`net.http_post`), sending only the row id and the kind;
  - the function URL and a shared secret are read from **Supabase Vault**, as `vault.decrypted_secrets` named
    `notify_url` and `notify_secret`. Don't hard-code them. If they're missing, the trigger does nothing and never
    blocks the insert.
- Edge Function `supabase/functions/notify/index.ts` (Deno):
  - check the `x-notify-secret` header against the env `NOTIFY_SECRET`;
  - read the booking or review with the service-role client (env `SUPABASE_SERVICE_ROLE_KEY` and `SUPABASE_URL`,
    which Supabase provides);
  - send web push to every subscription using `npm:web-push`, with VAPID keys from env `VAPID_PUBLIC_KEY`,
    `VAPID_PRIVATE_KEY` and `VAPID_SUBJECT`;
  - delete subscriptions that return 404 or 410;
  - **the push must not contain client phone numbers or emails.** Service, day, time and first name are fine.
- Demo mode (`?demo=1`) must keep working. Screenshots at 500 px of the install and notification controls go in
  `ops/reports/grant/shots/`.

## Out of scope
- Creating VAPID keys, setting secrets, deploying the function or running SQL on the live project: Chillo does
  those. Just give exact instructions in your report.
- Play Store, paid services, any account sign-up.

## Git
- Branch `grant/app-notifications` from `origin/main`.
- Commit, push, and open a draft PR into `main`. Never push to or merge into `main`.
- Finish with your report (`ops/reports/grant/2026-12-22.md`, appended).
