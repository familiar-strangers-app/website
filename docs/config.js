// Fill these in from Supabase. Click "Connect" at the top of your project,
// or go to Project Settings > API Keys.
// Use the PUBLISHABLE key (starts with sb_publishable_). It's safe on a
// public website: the database only lets it ADD signups (see
// supabase/schema.sql), never read them. Never put the secret key here.
window.FS_CONFIG = {
  SUPABASE_URL: 'https://wbxeqxogzdcguwahoqnp.supabase.co',
  SUPABASE_ANON_KEY: 'sb_publishable_bQbMo-zAwUMGDaTL-6GuVQ_ALxrE7Ac',
  // Map tiles from CARTO (carto.com/basemaps/apikey). This key is meant to sit in the page,
  // like the publishable key above.
  CARTO_KEY: 'cb1_5krd_1_9a57da5098e9316e4d537d7e',
  // The sign-in box's captcha: the SITE key of a Cloudflare Turnstile widget (public, meant to sit in the page; the
  // secret key goes in Supabase's Auth settings, never here). Empty: no captcha, and nothing is loaded from Cloudflare.
  TURNSTILE_SITE_KEY: '0x4AAAAAAG4rDWJEBnnw8PCk'
};
