// DJ Nails site settings. See README.md, "Online booking and DJ's dashboard".
//
// Paste the two values from Supabase > Project Settings > API here.
// The anon (public) key is meant to be public: the database rules (supabase/schema.sql) protect the data.
// NEVER paste the service_role key, or any email or SMS provider key, into this file or anywhere in the site.
//
// While both are empty the site works exactly as before: text-to-book form and the built-in photos.
window.DJ_CONFIG = {
  SUPABASE_URL: 'https://dstkieuqlkedmyrxrgkx.supabase.co',
  SUPABASE_ANON_KEY: 'sb_publishable_XRyHwi1zb6O5I_CjdUl63A_D-jNKex3'
};
