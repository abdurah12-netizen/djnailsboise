# Brief: new logo and rose-copper colour (Grant), 2026-12-22

The owner wants:
1. **The pink replaced with the colour of DJ's logo.** The reference is `ops/brand/logo-reference.jpg`, a
   screenshot of DJ's own Instagram highlight: a rose-gold / copper foil logo pressed into white paper.
2. **That logo as the main logo** everywhere the "DJ Nails" script logo is used now.

## The logo
- It reads, from top to bottom:
  - a monogram: a big open "D" outline with a lowercase "j" and a capital "N" inside, in thin lines and
    rectangular strokes;
  - "DJ NAILS" in a thin, wide serif in capitals;
  - "SALON & SPA" in small, spaced capitals.
- The reference is a photo of a mock-up, taken at an angle on textured paper. **Recreate it as clean, flat SVG
  vector art** (`logo.svg` for the full lock-up, and `logo-mark.svg` for the monogram alone), straight on, not
  angled.
  - Match the shapes and proportions as closely as you can.
  - Use a web font that is close to the "DJ NAILS" type (for example Cormorant, Marcellus or Cinzel; pick the
    closest) or convert the text to paths.
- It's DJ's own brand, so reproducing it faithfully is the goal. Do not "improve" the design.
- Use it in:
  - the header (the monogram or a small lock-up), the hero (the full lock-up) and the footer;
  - `admin.html` ("Hi DJ" can stay as text);
  - the app icons: regenerate `icons/*` with the monogram, using `ops/tools/make_icons.py` or a new script;
  - the favicon;
  - the manifest name stays "DJ Nails Studio".
- Update the page title and meta description to include "Salon & Spa" where it reads naturally.

## The colour
- Sample the rose-copper from the reference (it's roughly in the #9a5b4f to #b97a6c family). Build a small
  palette: a main rose-copper, a lighter highlight for text on black, and a soft gradient like the current
  `--gold` for buttons, so it still feels like foil.
- Replace `--pink`, `--rose` and every pink use, including:
  - the "Now open" pill;
  - the "Garden City studio" badge;
  - the pink "Visit" section background;
  - the heart;
  - links;
  - the admin dashboard accents.
- Decide whether the gold stays. The look should be **black with rose-copper**, so where gold clashes, move it to
  the rose-copper gradient. Keep good contrast (WCAG AA for body text on the dark background).

## Check
- Screenshots before and after at 500 px and 1200 px of the home page top, the services, the Visit section and
  the footer, plus the admin sign-in and an admin tab using `?demo=1`, plus the new app icon. Put them in
  `ops/reports/grant/shots/`.
- Headless Edge at `C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe` (window at least 500 px wide).
- Nothing about booking, the database or notifications changes.

## Git
- Branch `grant/rose-brand` (this worktree), from main.
- Commit, push, and open a draft PR into `main`. Never push to or merge into `main`.
- Append your report to `ops/reports/grant/2026-12-22.md`.
