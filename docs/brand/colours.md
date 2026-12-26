# AnchorClub colour theme

The one colour theme for every AnchorClub logo, page picture and banner. It comes from the live
home page: the "All one sky" banner (`src/assets/sky-phone.webp`, `sky-wide.webp`) and the
Earth Card 地球证 image. When you make a new logo or picture, take its colours from this page.

## Sky (the main colour)

| Name | Value | Where it comes from / used for |
| --- | --- | --- |
| Sky top | `#0a3c96` | Top of the home banner sky gradient |
| Sky bottom | `#50a0eb` | Bottom of the home banner sky gradient |
| Sky fallback | `#1b5fbf` | Banner background while the picture loads |
| Cloud | `#ffffff` | Cloud tops, text and outlines on the sky |
| Cloud shade | `#cde1f5` | Cloud undersides, second shade of white things |
| Sun glow | `#fffae6` | Soft glow in the sky (top right of the banner) |

The sky always runs **dark at the top to light at the bottom** (`#0a3c96` → `#50a0eb`).

## Site colours (already in `src/index.css`)

| Name | Value | Used for |
| --- | --- | --- |
| `brand-50` | `#eef6ff` | Pale backgrounds, active menu item |
| `brand-100` | `#d9eaff` | Borders on pale backgrounds |
| `brand-600` | `#1d5fd6` | Buttons, links, the active tab |
| `brand-700` | `#184db0` | Button hover |
| `brand-900` | `#10294f` | Navy: the brand name and dark text |

## Page background

| Name | Value | Used for |
| --- | --- | --- |
| Page background | `#f8fafc` (Tailwind `slate-50`) | Behind the cards on every page, set on `body` in `src/index.css` |

It is a plain light colour, never a picture, so the sky banner and the logos stand out on it.
Keep it light: on a deeper blue such as `brand-100` the small grey writing (`slate-500`) drops below
4.5 to 1 and gets hard to read.

## Love Peace & Joy accents

Small touches only, on top of the sky. Use one or two in a picture, never as a large background.

| Meaning | Name | Value | Shape |
| --- | --- | --- | --- |
| Love | Heart red | `#e5484d` (dark edge `#b83238`) | Heart |
| Peace | Dove white | `#ffffff` with navy `#10294f` outline | Dove, olive leaf |
| Joy | Sun gold | `#ffc83d` (rays `#f0a81e`) | Sun, smile |
| Earth | Ocean | `#50a0eb` → `#1d5fd6` | Globe sea |
| Earth | Land green | `#3fb873` | Globe land only |

## Rules

1. Sky blue leads. A logo or banner sits on the sky gradient, or on white / `brand-50` when it
   has to stand alone.
2. Text on the sky is white with a soft navy shadow (`0 2px 10px rgb(10 50 120 / 0.35)`), as on
   the home banner. Text on white is navy `#10294f`.
   White words never sit on clouds or the sun glow: place the sky so the dark top is behind the words,
   and add a navy veil of Sky top `#0a3c96` where needed (30% on the News banner). Every word must
   reach 4.5 to 1 against the lightest sky behind it (3 to 1 for big bold titles), on phone and PC widths.
   The home banner is left as it is, by the owner's choice (its tagline measures about 3.6 to 4.4 to 1 on some screens).
3. Accents are small: a heart, a sun, a dove. Green is only for the Earth's land.
4. No new colours without adding them here first.
5. The five element badges (金 Gold, 木 Wood, 水 Water, 火 Fire, 土 Earth) are round coins, each in
   its own element colour (see "Element coins" below). They are the one place where a colour other
   than sky blue leads, because each element must be told apart at a glance. The small text labels
   beside them keep their own colours in `src/ui/kit.tsx`.

## Element coins

The owner's own five coins (Dec 2026), shown for every member who has that element: on the Profile,
in the Clients list and in member details. A Super Admin has no element and shows "All elements".
Each coin runs from a light shade at the top left to a deep shade at the bottom right, with a thin
white ring inside the rim and the character in a deep shade of the same colour. The values below are
measured from the coins.

| Element | Light (top left) | Deep (bottom right) | Character |
| --- | --- | --- | --- |
| 金 Gold | `#f5efd1` | `#c69c30` | `#8b6816` |
| 木 Wood | `#cde9d8` | `#297347` | `#10361d` |
| 水 Water | `#cce2f1` | `#1e5a91` | `#0f2b49` |
| 火 Fire | `#fad5cd` | `#b82526` | `#581010` |
| 土 Earth | `#ead8c6` | `#815326` | `#41240e` |

Any new picture about an element takes its colours from this row. Images: `src/assets/elements/`
(256 px WebP, see-through outside the coin).

## Files

- Home banner sky: `src/assets/sky-phone.webp`, `src/assets/sky-wide.webp`
- News logo (chosen: Three Blessings): `src/assets/news-logo.svg`
- News logo ideas: `docs/brand/news-logo-ideas/` (made by `make_logos.py`, which uses these values)
- App logo and icon (chosen: Earth and heart anchor): `docs/design/app-redesign/logo-4.svg`. Pictures made from it:
  `mobile/assets/logo.png` (in the app) and `mobile/assets/icon/` (the Android and iPhone icons)
- Element coins: `src/assets/elements/gold.webp`, `wood.webp`, `water.webp`, `fire.webp`, `earth.webp`
  (the phone app has its own copy in `mobile/assets/elements/`)
