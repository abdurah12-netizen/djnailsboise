// DJ Nails data layer, shared by index.html and admin.html.
//
// DJ.init() resolves to one of:
//   - a Supabase store, when config.js has SUPABASE_URL and SUPABASE_ANON_KEY;
//   - an in-memory demo store, when the page URL has ?demo=1 (nothing is saved anywhere);
//   - null, when neither: the page then keeps its built-in behaviour (text-to-book, built-in photos).
(function () {
  'use strict';

  // supabase-js v2, pinned, with Subresource Integrity. Only loaded when Supabase is configured.
  var SUPABASE_JS = 'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.121.0/dist/umd/supabase.js';
  var SUPABASE_SRI = 'sha384-8iyj9fdzaHyaEbnrpV+/XO7DfQDpyCLUCXjvf8ZUSCdo2V6Tl2aFEkgp+PKsaN+p';
  var BUCKET = 'photos';

  // ---------- helpers shared by both pages ----------
  var pad = function (n) { return String(n).padStart(2, '0'); };
  var U = {
    esc: function (s) {
      return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) {
        return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c];
      });
    },
    // Local calendar date <-> "YYYY-MM-DD"
    iso: function (d) { return d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate()); },
    parseISO: function (s) { var p = s.split('-').map(Number); return new Date(p[0], p[1] - 1, p[2]); },
    addDays: function (d, n) { var x = new Date(d.getFullYear(), d.getMonth(), d.getDate()); x.setDate(x.getDate() + n); return x; },
    today: function () { var d = new Date(); return new Date(d.getFullYear(), d.getMonth(), d.getDate()); },
    // "HH:MM[:SS]" <-> minutes after midnight
    mins: function (t) { var p = String(t).split(':').map(Number); return p[0] * 60 + (p[1] || 0) + (p[2] || 0) / 60; },
    hhmm: function (m) { return pad(Math.floor(m / 60)) + ':' + pad(Math.round(m % 60)); },
    time12: function (t) {
      var m = typeof t === 'number' ? t : U.mins(t), h = Math.floor(m / 60), mm = Math.round(m % 60);
      return (h % 12 || 12) + ':' + pad(mm) + ' ' + (h < 12 ? 'AM' : 'PM');
    },
    dayLong: function (s) { return U.parseISO(s).toLocaleDateString('en-US', { weekday: 'long', month: 'long', day: 'numeric' }); },
    dayShort: function (s) { return U.parseISO(s).toLocaleDateString('en-US', { weekday: 'short', month: 'short', day: 'numeric' }); },
    digits: function (s) { return String(s || '').replace(/\D/g, ''); },
    phoneOk: function (s) { return /^1?[2-9]\d{9}$/.test(U.digits(s)); },
    phonePretty: function (s) {
      var d = U.digits(s).replace(/^1(?=\d{10}$)/, '');
      return d.length === 10 ? d.slice(0, 3) + '-' + d.slice(3, 6) + '-' + d.slice(6) : String(s || '');
    },
    phoneE164: function (s) { var d = U.digits(s); return d.length === 10 ? '+1' + d : '+' + d; },
    // Works on iPhone and Android.
    smsLink: function (phone, body) { return 'sms:' + U.phoneE164(phone) + '?&body=' + encodeURIComponent(body); },
    // Open start times for one day, from the weekly hours and busy list.
    slotsFor: function (isoDay, availability, busy, now) {
      var day = U.parseISO(isoDay), row = null;
      for (var i = 0; i < availability.length; i++) if (Number(availability[i].weekday) === day.getDay()) row = availability[i];
      if (!row) return [];
      var len = Number(row.slot_minutes) || 60, start = U.mins(row.start_time), end = U.mins(row.end_time);
      var todayISO = U.iso(now), nowM = now.getHours() * 60 + now.getMinutes();
      var mine = busy.filter(function (b) { return b.busy_date === isoDay; }).map(function (b) {
        var f = U.mins(b.busy_from), t = U.mins(b.busy_to);
        return [f, t > f ? t : f + 1];
      });
      var out = [];
      for (var s = start; s + len <= end; s += len) {
        if (isoDay === todayISO && s <= nowM + 60) continue; // nothing in the next hour
        var clash = mine.some(function (r) { return r[0] < s + len && r[1] > s; });
        if (!clash) out.push(U.hhmm(s));
      }
      return out;
    }
  };

  function friendlyError(err) {
    var msg = String((err && (err.message || err.details)) || err || '');
    if (err && err.code === '23505') return { code: 'taken', message: 'Sorry, that time was just taken. Please pick another.' };
    if (/too_many_requests/.test(msg)) return { code: 'limit', message: 'You already have open requests. DJ will text you soon, or text her at 986-910-9974.' };
    if (/row-level security|violates row-level/i.test(msg)) return { code: 'closed', message: 'That time is no longer open. Please pick another.' };
    if (/check constraint/i.test(msg)) return { code: 'invalid', message: 'Please check your details and try again.' };
    return { code: 'error', message: 'Something went wrong. Please try again, or text DJ at 986-910-9974.' };
  }
  function fail(err) { var f = friendlyError(err); var e = new Error(f.message); e.code = f.code; e.cause = err; throw e; }
  function must(res) { if (res.error) fail(res.error); return res.data; }

  function loadScript(src, integrity) {
    return new Promise(function (resolve, reject) {
      var s = document.createElement('script');
      s.src = src; s.integrity = integrity; s.crossOrigin = 'anonymous'; s.referrerPolicy = 'no-referrer';
      s.onload = resolve; s.onerror = function () { reject(new Error('Could not load ' + src)); };
      document.head.appendChild(s);
    });
  }

  // ---------- Supabase store ----------
  function supabaseStore(url, key) {
    // Arriving from a password-reset / invite email link (read before the client consumes the URL).
    var recovery = /type=(recovery|invite)/.test(location.hash);
    var sb = window.supabase.createClient(url, key, { auth: { persistSession: true, autoRefreshToken: true } });
    var photoUrl = function (path) { return sb.storage.from(BUCKET).getPublicUrl(path).data.publicUrl; };
    var withUrl = function (rows) { return rows.map(function (p) { p.url = photoUrl(p.path); return p; }); };
    return {
      mode: 'supabase',
      // public
      getAvailability: async function () { return must(await sb.from('availability').select('weekday,start_time,end_time,slot_minutes').order('weekday')); },
      getBusy: async function (from, to) { return must(await sb.rpc('busy_slots', { p_from: from, p_to: to })); },
      requestBooking: async function (b) { must(await sb.from('bookings').insert(b)); },
      getPhotos: async function () { return withUrl(must(await sb.from('photos').select('id,path,caption,sort_order').eq('visible', true).order('sort_order').order('created_at'))); },
      getReviews: async function () { return must(await sb.from('reviews').select('id,name,text,rating,created_at').eq('status', 'approved').order('created_at', { ascending: false }).limit(30)); },
      submitReview: async function (r) { must(await sb.from('reviews').insert(r)); },
      // admin
      getSession: async function () { return (await sb.auth.getSession()).data.session; },
      signIn: async function (email, password) {
        var r = await sb.auth.signInWithPassword({ email: email, password: password });
        if (r.error) { var e = new Error('That email and password didn\u2019t work. Please try again.'); e.cause = r.error; throw e; }
        return r.data.session;
      },
      signOut: async function () { await sb.auth.signOut(); },
      recovery: recovery,
      sendPasswordLink: async function (email) {
        var r = await sb.auth.resetPasswordForEmail(email, { redirectTo: location.origin + location.pathname });
        if (r.error) throw new Error('Could not send the email. Please try again in a minute.');
      },
      setPassword: async function (pw) {
        var r = await sb.auth.updateUser({ password: pw });
        if (r.error) throw new Error(r.error.message || 'Could not save the password.');
      },
      isAdmin: async function () { var r = await sb.rpc('is_admin'); return !r.error && r.data === true; },
      listBookings: async function (fromISO) {
        return must(await sb.from('bookings').select('*').gte('date', fromISO).order('date').order('start_time'));
      },
      setBookingStatus: async function (id, status) { must(await sb.from('bookings').update({ status: status }).eq('id', id)); },
      saveAvailability: async function (rows) {
        var open = rows.map(function (r) { return r.weekday; });
        if (rows.length) must(await sb.from('availability').upsert(rows, { onConflict: 'weekday' }));
        var closed = [0, 1, 2, 3, 4, 5, 6].filter(function (d) { return open.indexOf(d) < 0; });
        if (closed.length) must(await sb.from('availability').delete().in('weekday', closed));
      },
      listBlocked: async function (fromISO) { return must(await sb.from('blocked_times').select('*').gte('day', fromISO).order('day').order('start_time', { nullsFirst: true })); },
      addBlocked: async function (row) { must(await sb.from('blocked_times').insert(row)); },
      deleteBlocked: async function (id) { must(await sb.from('blocked_times').delete().eq('id', id)); },
      listAllPhotos: async function () { return withUrl(must(await sb.from('photos').select('*').order('sort_order').order('created_at'))); },
      uploadPhoto: async function (blob, caption, sortOrder) {
        var path = new Date().toISOString().slice(0, 10) + '/' + Date.now().toString(36) + Math.random().toString(36).slice(2, 8) + '.jpg';
        var up = await sb.storage.from(BUCKET).upload(path, blob, { contentType: 'image/jpeg', cacheControl: '31536000', upsert: false });
        if (up.error) fail(up.error);
        var ins = await sb.from('photos').insert({ path: path, caption: caption || null, sort_order: sortOrder, visible: true });
        if (ins.error) { await sb.storage.from(BUCKET).remove([path]); fail(ins.error); }
      },
      updatePhoto: async function (id, patch) { must(await sb.from('photos').update(patch).eq('id', id)); },
      deletePhoto: async function (p) {
        must(await sb.from('photos').delete().eq('id', p.id));
        await sb.storage.from(BUCKET).remove([p.path]);
      },
      listAllReviews: async function () { return must(await sb.from('reviews').select('*').order('created_at', { ascending: false })); },
      setReviewStatus: async function (id, status) { must(await sb.from('reviews').update({ status: status }).eq('id', id)); },
      addReview: async function (r) { must(await sb.from('reviews').insert(Object.assign({ status: 'approved', source: 'dj' }, r))); },
      deleteReview: async function (id) { must(await sb.from('reviews').delete().eq('id', id)); },
      // Push notifications for this device (supabase/push.sql). Rows are private to the admin who saved them.
      savePushSubscription: async function (sub, userAgent) {
        var k = sub.keys || {};
        var r = await sb.from('push_subscriptions').insert({ endpoint: sub.endpoint, p256dh: k.p256dh, auth: k.auth, user_agent: String(userAgent || '').slice(0, 400) });
        // 23505 = this phone is already saved, which is fine.
        if (r.error && r.error.code !== '23505') { var e = new Error('Could not save notifications for this phone. Please try again.'); e.cause = r.error; throw e; }
      },
      deletePushSubscription: async function (endpoint) {
        var r = await sb.from('push_subscriptions').delete().eq('endpoint', endpoint);
        if (r.error) { var e = new Error('Could not turn off notifications. Please try again.'); e.cause = r.error; throw e; }
      }
    };
  }

  // ---------- Demo store (?demo=1): sample data in memory, nothing is saved ----------
  function samplePhoto(n) {
    var tones = [['#f2bccb', '#c99567'], ['#e9a3b6', '#3a2326'], ['#f6dcb6', '#e9a3b6'], ['#b8875c', '#f2bccb'], ['#1a1415', '#e9a3b6']];
    var t = tones[n % tones.length];
    var svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 400 500"><defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1">' +
      '<stop offset="0" stop-color="' + t[0] + '"/><stop offset="1" stop-color="' + t[1] + '"/></linearGradient></defs>' +
      '<rect width="400" height="500" fill="url(#g)"/>' +
      [70, 140, 210, 280].map(function (x, i) { return '<rect x="' + x + '" y="' + (150 + Math.abs(i - 1.5) * 30) + '" width="52" height="120" rx="26" fill="#fff" fill-opacity=".85"/>' + '<rect x="' + x + '" y="' + (150 + Math.abs(i - 1.5) * 30) + '" width="52" height="34" rx="17" fill="#fff"/>'; }).join('') +
      '<text x="200" y="420" font-family="Georgia,serif" font-size="30" text-anchor="middle" fill="#1a1012" fill-opacity=".7">Sample set ' + (n + 1) + '</text></svg>';
    return 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(svg);
  }

  function demoStore() {
    var T = U.today(), D = function (n) { return U.iso(U.addDays(T, n)); };
    var nextDow = function (dow, minAhead) { for (var i = minAhead; i < minAhead + 8; i++) if (U.addDays(T, i).getDay() === dow) return i; return minAhead; };
    var id = 0, nid = function () { return 'demo-' + (++id); };
    var ago = function (h) { return new Date(Date.now() - h * 3600e3).toISOString(); };
    var db = {
      availability: [
        { weekday: 2, start_time: '10:00:00', end_time: '18:00:00', slot_minutes: 60 },
        { weekday: 3, start_time: '10:00:00', end_time: '18:00:00', slot_minutes: 60 },
        { weekday: 4, start_time: '12:00:00', end_time: '20:00:00', slot_minutes: 60 },
        { weekday: 5, start_time: '10:00:00', end_time: '18:00:00', slot_minutes: 60 },
        { weekday: 6, start_time: '09:00:00', end_time: '15:00:00', slot_minutes: 90 }
      ],
      blocked: [
        { id: nid(), day: D(nextDow(5, 8)), start_time: null, end_time: null, reason: 'Day off' },
        { id: nid(), day: D(nextDow(3, 1)), start_time: '13:00:00', end_time: '15:00:00', reason: 'Dentist' }
      ],
      bookings: [
        { id: nid(), created_at: ago(2), client_name: 'Maya R.', client_phone: '208-555-0142', client_email: 'maya@example.com', service: 'Acrylic full set + Chrome or cat eye', date: D(nextDow(2, 1)), start_time: '11:00:00', notes: 'Coffin shape, medium. Have gel polish on now.', status: 'pending', decided_at: null },
        { id: nid(), created_at: ago(5), client_name: 'Jasmine T.', client_phone: '(208) 555-0177', client_email: null, service: 'French tip full set', date: D(nextDow(4, 2)), start_time: '15:00:00', notes: 'V French with a few rhinestones please', status: 'pending', decided_at: null },
        { id: nid(), created_at: ago(20), client_name: 'Alexis P.', client_phone: '208-555-0119', client_email: null, service: 'Gel polish pedicure', date: D(nextDow(6, 3)), start_time: '10:30:00', notes: '', status: 'pending', decided_at: null },
        { id: nid(), created_at: ago(30), client_name: 'Brianna K.', client_phone: '208-555-0163', client_email: 'bri@example.com', service: 'Soft gel fill', date: D(nextDow(2, 1)), start_time: '14:00:00', notes: '', status: 'approved', decided_at: ago(28) },
        { id: nid(), created_at: ago(50), client_name: 'Sofia L.', client_phone: '208-555-0108', client_email: null, service: 'Gel-X full set + Nail art', date: D(nextDow(3, 1)), start_time: '10:00:00', notes: 'Pink ombre', status: 'approved', decided_at: ago(40) },
        { id: nid(), created_at: ago(70), client_name: 'Kayla M.', client_phone: '208-555-0181', client_email: null, service: 'Acrylic fill', date: D(nextDow(5, 1)), start_time: '16:00:00', notes: '', status: 'approved', decided_at: ago(60) },
        { id: nid(), created_at: ago(90), client_name: 'Emma W.', client_phone: '208-555-0125', client_email: null, service: 'Polish change', date: D(nextDow(4, 1)), start_time: '12:00:00', notes: '', status: 'declined', decided_at: ago(80) }
      ],
      reviews: [
        { id: nid(), created_at: ago(400), name: 'Brianna K.', text: 'DJ is so sweet and so detailed. My French set lasted almost four weeks without a single lift!', rating: 5, status: 'approved', source: 'client' },
        { id: nid(), created_at: ago(300), name: 'Sofia L.', text: 'Cute studio, on time, and she nailed the pink ombre I showed her. Booking again for my birthday.', rating: 5, status: 'approved', source: 'client' },
        { id: nid(), created_at: ago(200), name: 'Kayla M.', text: 'Best fill I\u2019ve had in Boise. Gentle with my cuticles too.', rating: 5, status: 'approved', source: 'dj' },
        { id: nid(), created_at: ago(10), name: 'Maya R.', text: 'Loved my chrome set, thank you DJ!', rating: 5, status: 'pending', source: 'client' },
        { id: nid(), created_at: ago(8), name: 'Ana', text: 'Great vibe, will be back.', rating: 4, status: 'pending', source: 'client' },
        { id: nid(), created_at: ago(500), name: 'test', text: 'asdf', rating: 1, status: 'hidden', source: 'client' }
      ],
      push: [],
      photos: [0, 1, 2, 3, 4].map(function (n) { return { id: nid(), created_at: ago(100 - n), path: 'sample-' + n + '.jpg', caption: ['Nude V French with gems', 'Milky pink with hearts', 'Gold chrome almonds', 'Soft pink ombre', 'Black and pink art'][n], sort_order: n, visible: n !== 4, url: samplePhoto(n) }; })
    };
    var wait = function (v) { return new Promise(function (r) { setTimeout(function () { r(v); }, 120); }); };
    var copy = function (x) { return JSON.parse(JSON.stringify(x)); };
    var byDateTime = function (a, b) { return (a.date + a.start_time).localeCompare(b.date + b.start_time); };
    var signedIn = false;
    return {
      mode: 'demo',
      getAvailability: function () { return wait(copy(db.availability)); },
      getBusy: function (from, to) {
        var rows = db.bookings.filter(function (b) { return (b.status === 'pending' || b.status === 'approved') && b.date >= from && b.date <= to; })
          .map(function (b) { return { busy_date: b.date, busy_from: b.start_time, busy_to: b.start_time }; })
          .concat(db.blocked.map(function (t) { return { busy_date: t.day, busy_from: t.start_time || '00:00:00', busy_to: t.end_time || '23:59:59' }; }));
        return wait(rows);
      },
      requestBooking: function (b) {
        if (db.bookings.some(function (x) { return x.date === b.date && x.start_time.slice(0, 5) === b.start_time.slice(0, 5) && (x.status === 'pending' || x.status === 'approved'); })) {
          return wait().then(function () { fail({ code: '23505' }); });
        }
        db.bookings.push(Object.assign({ id: nid(), created_at: new Date().toISOString(), status: 'pending', decided_at: null }, b));
        return wait();
      },
      getPhotos: function () { return wait(copy(db.photos.filter(function (p) { return p.visible; }).sort(function (a, b) { return a.sort_order - b.sort_order; }))); },
      getReviews: function () { return wait(copy(db.reviews.filter(function (r) { return r.status === 'approved'; }))); },
      submitReview: function (r) { db.reviews.unshift(Object.assign({ id: nid(), created_at: new Date().toISOString(), status: 'pending', source: 'client' }, r)); return wait(); },
      getSession: function () { return wait(signedIn ? { user: { email: 'dj@example.com' } } : null); },
      signIn: function (email, pw) {
        if (!email || !pw) return wait().then(function () { throw new Error('Enter any email and password (demo).'); });
        signedIn = true; return wait({ user: { email: email } });
      },
      signOut: function () { signedIn = false; return wait(); },
      recovery: false,
      sendPasswordLink: function () { return wait(); },
      setPassword: function () { return wait(); },
      isAdmin: function () { return wait(signedIn); },
      listBookings: function (fromISO) { return wait(copy(db.bookings.filter(function (b) { return b.date >= fromISO; }).sort(byDateTime))); },
      setBookingStatus: function (bid, status) { db.bookings.forEach(function (b) { if (b.id === bid) { b.status = status; b.decided_at = new Date().toISOString(); } }); return wait(); },
      saveAvailability: function (rows) { db.availability = copy(rows); return wait(); },
      listBlocked: function (fromISO) { return wait(copy(db.blocked.filter(function (t) { return t.day >= fromISO; }).sort(function (a, b) { return (a.day + (a.start_time || '')).localeCompare(b.day + (b.start_time || '')); }))); },
      addBlocked: function (row) { db.blocked.push(Object.assign({ id: nid() }, row)); return wait(); },
      deleteBlocked: function (bid) { db.blocked = db.blocked.filter(function (t) { return t.id !== bid; }); return wait(); },
      listAllPhotos: function () { return wait(copy(db.photos.sort(function (a, b) { return a.sort_order - b.sort_order; }))); },
      uploadPhoto: function (blob, caption, sortOrder) {
        db.photos.push({ id: nid(), created_at: new Date().toISOString(), path: 'upload.jpg', caption: caption || null, sort_order: sortOrder, visible: true, url: URL.createObjectURL(blob) });
        return wait();
      },
      updatePhoto: function (pid, patch) { db.photos.forEach(function (p) { if (p.id === pid) Object.assign(p, patch); }); return wait(); },
      deletePhoto: function (p) { db.photos = db.photos.filter(function (x) { return x.id !== p.id; }); return wait(); },
      listAllReviews: function () { return wait(copy(db.reviews)); },
      setReviewStatus: function (rid, status) { db.reviews.forEach(function (r) { if (r.id === rid) r.status = status; }); return wait(); },
      addReview: function (r) { db.reviews.unshift(Object.assign({ id: nid(), created_at: new Date().toISOString(), status: 'approved', source: 'dj' }, r)); return wait(); },
      deleteReview: function (rid) { db.reviews = db.reviews.filter(function (r) { return r.id !== rid; }); return wait(); },
      savePushSubscription: function (sub) { if (db.push.indexOf(sub.endpoint) < 0) db.push.push(sub.endpoint); return wait(); },
      deletePushSubscription: function (endpoint) { db.push = db.push.filter(function (e) { return e !== endpoint; }); return wait(); }
    };
  }

  var ready = null;
  window.DJ = {
    util: U,
    isDemo: /[?&]demo=1(&|$)/.test(location.search),
    init: function () {
      if (ready) return ready;
      var cfg = window.DJ_CONFIG || {};
      if (window.DJ.isDemo) ready = Promise.resolve(demoStore());
      else if (cfg.SUPABASE_URL && cfg.SUPABASE_ANON_KEY) {
        ready = loadScript(SUPABASE_JS, SUPABASE_SRI)
          .then(function () { return supabaseStore(cfg.SUPABASE_URL, cfg.SUPABASE_ANON_KEY); })
          .catch(function (e) { console.warn('DJ Nails: online features unavailable', e); return null; });
      } else ready = Promise.resolve(null);
      return ready;
    }
  };
})();
