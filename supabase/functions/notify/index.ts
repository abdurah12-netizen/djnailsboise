// DJ Nails: Edge Function "notify". Sends a web push to every admin phone that turned notifications on.
//
// Called only by the database triggers in supabase/push.sql, through pg_net, with
//   header  x-notify-secret: <NOTIFY_SECRET>
//   body    {"kind": "booking" | "review", "id": "<row uuid>"}
//
// Secrets (Supabase > Edge Functions > Secrets; never in git or the website):
//   NOTIFY_SECRET       same value as the Vault secret "notify_secret"
//   VAPID_PUBLIC_KEY    same value as VAPID_PUBLIC_KEY in config.js
//   VAPID_PRIVATE_KEY   private half, only here
//   VAPID_SUBJECT       e.g. https://djnailsboise.com
// Provided by Supabase automatically: SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY
// (fallback: a secret named NOTIFY_SERVICE_KEY, see below).
//
// Deploy with JWT verification OFF (the trigger sends the shared secret instead of a user token).
//
// Privacy: the push never contains a client's phone number or email. A booking push carries the
// service, day and time; a review push carries the star rating and the reviewer's first name.

import webpush from 'npm:web-push@3.6.7';
import { createClient } from 'npm:@supabase/supabase-js@2';

type Kind = 'booking' | 'review';
type Sub = { id: string; endpoint: string; p256dh: string; auth: string; user_id: string };

const env = (k: string) => (Deno.env.get(k) ?? '').trim();
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const DAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });

// Constant-time comparison of the shared secret.
function sameSecret(a: string, b: string): boolean {
  const x = new TextEncoder().encode(a), y = new TextEncoder().encode(b);
  let diff = x.length ^ y.length;
  for (let i = 0; i < Math.max(x.length, y.length); i++) diff |= (x[i] ?? 0) ^ (y[i] ?? 0);
  return diff === 0;
}

// "2026-12-23" -> "Wed Dec 23" (a calendar date, so no time zone maths).
function day(iso: string): string {
  const [y, m, d] = iso.split('-').map(Number);
  const dow = new Date(Date.UTC(y, m - 1, d)).getUTCDay();
  return `${DAYS[dow]} ${MONTHS[m - 1]} ${d}`;
}
// "14:30:00" -> "2:30 PM"
function time12(t: string): string {
  const [h, m] = t.split(':').map(Number);
  return `${h % 12 || 12}:${String(m).padStart(2, '0')} ${h < 12 ? 'AM' : 'PM'}`;
}
const firstName = (n: string) => (String(n || '').trim().split(/\s+/)[0] || 'a client').slice(0, 30);
const clip = (s: string, n: number) => (s.length > n ? s.slice(0, n - 1) + '\u2026' : s);

Deno.serve(async (req) => {
  if (req.method !== 'POST') return json({ error: 'method not allowed' }, 405);

  const secret = env('NOTIFY_SECRET');
  if (!secret || !sameSecret(req.headers.get('x-notify-secret') ?? '', secret)) return json({ error: 'unauthorized' }, 401);

  let kind: Kind, id: string;
  try {
    const b = await req.json();
    kind = b?.kind; id = b?.id;
  } catch {
    return json({ error: 'bad json' }, 400);
  }
  if ((kind !== 'booking' && kind !== 'review') || typeof id !== 'string' || !UUID.test(id)) return json({ error: 'bad request' }, 400);

  const vapidPublic = env('VAPID_PUBLIC_KEY'), vapidPrivate = env('VAPID_PRIVATE_KEY'), subject = env('VAPID_SUBJECT');
  if (!vapidPublic || !vapidPrivate || !subject) return json({ error: 'VAPID secrets not set' }, 500);

  // NOTIFY_SERVICE_KEY: optional, only if this project doesn't provide SUPABASE_SERVICE_ROLE_KEY
  // (then a "secret" API key from Project Settings > API Keys goes there).
  const serviceKey = env('SUPABASE_SERVICE_ROLE_KEY') || env('NOTIFY_SERVICE_KEY');
  if (!serviceKey) return json({ error: 'service key not available' }, 500);
  const sb = createClient(env('SUPABASE_URL'), serviceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  // Build the message. Only the columns we need: never client_phone or client_email.
  let payload: { title: string; body: string; url: string; tag: string };
  if (kind === 'booking') {
    const { data: b, error } = await sb.from('bookings').select('service,date,start_time,status').eq('id', id).maybeSingle();
    if (error) return json({ error: 'read failed' }, 500);
    if (!b || b.status !== 'pending') return json({ skipped: 'not a pending booking' });
    payload = {
      title: 'New booking request',
      body: `${clip(String(b.service), 90)}, ${day(b.date)} ${time12(b.start_time)}`,
      url: '/admin.html#requests',
      tag: `booking-${id}`,
    };
  } else {
    const { data: r, error } = await sb.from('reviews').select('name,rating,status,source').eq('id', id).maybeSingle();
    if (error) return json({ error: 'read failed' }, 500);
    if (!r || r.source !== 'client' || r.status !== 'pending') return json({ skipped: 'not a pending client review' });
    const n = Math.max(1, Math.min(5, Number(r.rating) || 5));
    payload = {
      title: 'New review to approve',
      body: `${'\u2605'.repeat(n)}${'\u2606'.repeat(5 - n)} from ${firstName(r.name)}`,
      url: '/admin.html#reviews',
      tag: `review-${id}`,
    };
  }

  // Only phones of people who are still admins.
  const { data: admins, error: aErr } = await sb.from('admins').select('user_id');
  if (aErr) return json({ error: 'read failed' }, 500);
  const adminIds = (admins ?? []).map((a: { user_id: string }) => a.user_id);
  if (!adminIds.length) return json({ sent: 0, removed: 0, failed: 0 });
  const { data: subs, error: sErr } = await sb.from('push_subscriptions')
    .select('id,endpoint,p256dh,auth,user_id').in('user_id', adminIds);
  if (sErr) return json({ error: 'read failed' }, 500);

  webpush.setVapidDetails(subject, vapidPublic, vapidPrivate);
  const message = JSON.stringify(payload);
  const results = await Promise.allSettled((subs as Sub[] ?? []).map((s) =>
    webpush.sendNotification({ endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } }, message,
      { TTL: 60 * 60 * 24, urgency: 'high' })));

  // 404/410: the phone unsubscribed or the subscription expired. Remove it.
  const gone: string[] = [];
  let sent = 0, failed = 0;
  results.forEach((r, i) => {
    if (r.status === 'fulfilled') { sent++; return; }
    const code = (r.reason as { statusCode?: number })?.statusCode;
    if (code === 404 || code === 410) gone.push((subs as Sub[])[i].id);
    else { failed++; console.error('push failed', code ?? '', String((r.reason as Error)?.message ?? r.reason).slice(0, 200)); }
  });
  if (gone.length) await sb.from('push_subscriptions').delete().in('id', gone);

  return json({ sent, removed: gone.length, failed });
});
