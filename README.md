# pickleball-screensaver-macos

[![Latest release](https://img.shields.io/github/v/release/denmanjohn-maker/pickleball-screensaver-macos)](https://github.com/denmanjohn-maker/pickleball-screensaver-macos/releases/latest)

A macOS screensaver that renders a stylized pickleball court with animated singles or doubles rallies and a scoreboard.

**Just want to install it?** Grab the signed, notarized installer from the
**[download page](https://pickleball-screensaver.pages.jdtechprojects.net/)** —
no build tools needed.

The left rail of widget-style cards shows current weather with a "good day to play?" badge, nearby tournaments, and drill of the day. A separate clock and team-colored scoreboard sit below the court.

## Court and game options

Choose one of sixteen **Appearance** presets, or rotate a selected subset at a
chosen interval, in **Options…**. Existing Classic and Black Light selections are
preserved.

| Appearance | Look |
|---|---|
| Classic | The original green/blue court and muted wallpaper. |
| Black Light | Neon court lines and fluorescent equipment on black. |
| Living Court | Classic colors with gentle ripples at live ball bounces and brief halos at paddle contact. |
| Ink-and-paper | Warm textured paper, watercolor court washes, charcoal lines, and an ink-like ball trail. |
| Rally Painting | Team-colored brushstrokes build up on a dark court across rallies, then gently dissolve when a game ends. Older strokes fade out during long games to keep the artwork bounded. |
| Sun-Faded Rec League | A nostalgic community court in weathered olive, faded teal, and warm cream, with subtle sun-worn grain. |
| Saturday Broadcast | Saturated teal and navy, golden court lines, broadcast-style accents, and a faint CRT scanline finish. |
| Picture Reveal | A selected photo hides under a silver court. The ball's path erases the cover in stripes, revealing more of the picture as the game goes on; each finished game shows the whole photo, then a new one starts covered. Use a Photos album (through the optional Pickleball Screensaver Helper menu bar app), a security-scoped local folder, or random [Lorem Picsum](https://picsum.photos) photos; a built-in image is used offline. |
| Love Match | Valentine's Day: a rose court with heart decals, upside-down-heart paddles, a Cupid's-arrow ball, heart bursts on bounces, hearts floating up the sky, and a Cupids vs Sweethearts scoreboard that calls zero "LOVE". |
| Haunted Court | Halloween: glowing orange lines on a moonlit court, cobwebbed corners, jack-o'-lantern paddles, a glowing eyeball for a ball, slime splats, tiny ghosts off every paddle, a dangling spider, bats, green fog, and Ghouls vs Goblins on the scoreboard. |
| Candy Cane Classic | Christmas: evergreen and crimson court with candy-cane lines, twinkling string lights on a tinsel net, Christmas-tree paddles, a snowball that splats on every bounce, falling snow, and Elves vs Reindeer on the scoreboard. |
| Star-Spangled Smash | 4th of July: a flag-styled court (striped kitchen, starry service boxes), bunting, stars-and-stripes star paddles, a bottle-rocket ball, spark bursts, and fireworks, with a big one after every rally; Stars vs Stripes on the scoreboard. |
| Midnight Rally | New Year's: a black-and-gold court with a clock face across the kitchen, clock paddles about to strike twelve, a mirror ball shedding glitter, confetti pops, champagne fizz off every paddle, falling confetti, fireworks, and Toasts vs Cheers on the scoreboard. At midnight on January 1 it fills the sky with fireworks and wishes you a happy new year for a minute. |
| Lucky Bounce | St. Patrick's Day: emerald service boxes around a gold kitchen with shamrock decals, shamrock paddles, a flipping gold coin for a ball, coin splashes on bounces, a rainbow behind the court, drifting clovers, and Shamrocks vs Leprechauns on the scoreboard. |
| Harvest Rally | Thanksgiving: burnt-orange service boxes, a gingham-tablecloth kitchen, turkey paddles, a cranberry ball trailing leaves, leaf scatters on bounces, a feather off every paddle, corn and leaves along the net, falling maple leaves, and Turkeys vs Pilgrims on the scoreboard. |
| Holiday Auto | Wears Midnight Rally from December 26 through January 7, Love Match all February, Lucky Bounce all March, Star-Spangled Smash all July, Haunted Court all October, Harvest Rally all November, Candy Cane Classic December 1–25, and Classic the rest of the year. Switches over on its own at midnight. |

These are mutually exclusive presets, not stacked effects. Rotation can sequence
any selected set, including Holiday Auto. All use the same
game mechanics and physics. Team A uses cyan paddles; Team B uses coral, or pink
in Black Light, with deeper ink shades on paper. Those identities stay fixed
on the scoreboard as the camera rotates.

**Court motion** offers a slow 12-second turn each minute (the default), the
original 6-second turn, or no spin. macOS **Reduce motion** disables court
spins and ambient wallpaper effects regardless of this choice.
High lobs gently ease the camera back when necessary to keep the ball visible;
Reduce motion uses fixed framing with extra headroom instead.

**Large displays.** The court, ball and paddles render at the display's full
resolution as long as the Mac keeps up with 60 fps. A Mac that can't (for
example an older Mac mini driving a 4K TV) lowers the resolution of the moving
court step by step, never below 1080 rows, while the clock, score and cards stay
sharp. It returns to full resolution once there is headroom again. Turn on
**Always render at full resolution** in Options to opt out.

To see the frame rate and the render scale the saver picked, turn on its
frame-time readout and restart the screensaver:

```bash
defaults -currentHost write ~/Library/Containers/com.apple.ScreenSaver.Engine.legacyScreenSaver/Data/Library/Preferences/ByHost/com.pickleball.screensaver ShowFrameStats -bool true
```

Use `-bool false` to hide it again.

**Rally style** chooses one of four named match personalities without changing
the rules:

- **Casual** keeps the balanced original rally distribution.
- **Dink Battle** favors longer, patient, cross-court kitchen exchanges.
- **Fast Hands** escalates dinks into speed-ups and hands battles sooner.
- **Power Game** favors third-shot drives, attacks, and decisive points.

Doubles favors kitchen exchanges and hands battles; singles favors passing
shots, deeper recovery, and selective approaches. Serving follows service-court
rules and side-out scoring, and players must let the serve and return bounce.
Kitchen balls can be played off the bounce, but players must reestablish
position outside the kitchen before volleying.

## Weather

Weather comes from the free [Open-Meteo](https://open-meteo.com) API — no API key needed. With the **Pickleball Screensaver Helper** installed (the installer adds it by default) and allowed to use Location Services, there is nothing to set up: the helper finds the nearest major city and the weather and tournament cards turn on by themselves. Otherwise, or to pick another city, open the screensaver's **Options…** sheet, check **Show weather**, type a city, click **Look Up**, and pick °F or °C; **Use My Location** switches back to the helper's city. The forecast refreshes every 30 minutes while the screensaver runs.
When weather is enabled, subtle background ambience follows the current
conditions and location-local daylight; without weather, the background still
uses the Mac's local time of day.

## Nearby tournaments

Check **Show nearby tournaments** in the same sheet to add a card listing upcoming tournaments near your weather city, sourced from the [Pickleball Tournament API](https://pickleballtournamentapi.com), which tracks each metro's tournaments within 100 miles of that metro's center. Choose whether to show the next 1 or 3 months. The API only tracks ~25 major US metro areas, so this works best when your weather city is close to one of those; if it's too far from any tracked metro, the card explains that instead of showing stale or misleading data. Tournament listings refresh about once an hour.

## Drill of the day

Check **Show drill of the day** in the same sheet to add a card with one drill, picked deterministically so it stays the same all day and changes the next. Pick **All levels** or a DUPR tier (3.0–5.0) to filter which drills come up.

## Build on macOS

```sh
make
```

That builds `PickleballScreensaver.saver`.

Run the deterministic simulation and projection regression checks with:

```sh
make test
```

These cover service rotations, kitchen legality, paddle contact, exact bounce
locations, shot-speed and ending distributions, frame-rate independence,
forced shot behaviors, camera framing throughout a full rotation, fractional
preview-frame bounds, seeded screenshots across locale/calendar/time-zone settings,
appearance persistence, artwork lifecycles and storage limits, and identical
seeded gameplay across appearances.

To install it for the current user:

```sh
make install
```

### Location, Photos albums and music: the Pickleball Screensaver Helper

macOS runs screen savers inside Apple's own host process, so a `.saver` never
appears under **Privacy & Security → Location Services**, **Photos** or
**Automation** and can't be granted any of them. All three go through
**Pickleball Screensaver Helper**
instead: a small menu bar app that the installer adds by default (uncheck it
under **Customize** to skip it). It was called Pickleball Photos before 2.10;
installing 2.10 replaces that app and keeps its Photos access and album.

**Location.** The helper asks for Location Services access and passes the
screen saver one place: the nearest of the ~25 metros the tournament API
tracks when you are within 60 miles of one, otherwise your town with rounded
coordinates. Your exact location stays in the helper. If weather was never set
up, the weather and tournament cards turn on with that city; a city you looked
up in Options is never replaced, and unchecking the cards is respected.

**Photos.** It asks
for Photos access, lets you choose an album from its menu, and keeps up to 500
of the album's newest photos as resized JPEGs (location and other metadata
removed) in **Pictures › Pickleball Photos**. It re-syncs when the album
changes. Nothing is uploaded. The screen saver can't read that folder until you
choose it once: in the screen saver's **Options…**, set **Picture Reveal** to
the Photos album source and click **Choose Pickleball Photos Folder…**.

**Music.** Under **Music** in the helper's menu, choose one of your Music
playlists (**Load Playlists from Music…** opens Music the first time, and
**Refresh Playlists from Music…** rereads them later) and a play order:
**Repeat** or **Shuffle and Repeat**. macOS asks once whether the helper may
control Music; until you allow it there, the screen saver starts no music. When the screen saver starts, the helper plays the
playlist and a **Now Playing** card above the drill shows the track, artist,
album, album art and progress; when the screen saver ends, the helper pauses
what it started. Music you were already listening to is left alone: the card
shows it, and it keeps playing afterwards. The helper sets Music's own shuffle
and repeat settings when it starts the playlist. Uncheck **Play music and show
Now Playing** in the screen saver's **Options…** to turn all of this off.

Photos, Location and controlling Music are the only permissions the helper
uses (no Full Disk Access), and each is optional. Without the helper, Options
doesn't offer the Photos source, **Use My Location** or the music checkbox.

For local testing, `make install-helper` builds the helper, copies it to
`/Applications`, and opens it.

To build a zip you can share with other Macs, run `make dist` — see
[DISTRIBUTING.md](DISTRIBUTING.md) for signing/notarization details and what
recipients need to do.

## Releases

Pushing a new `vX.Y` (or `vX.Y.Z`) tag builds, signs and notarizes the macOS
packages and publishes them as a GitHub Release. Manual **Release** action runs
build the packages and upload artifacts only, never a release.
See [DISTRIBUTING.md](DISTRIBUTING.md#cutting-a-release) for version bumps,
release assets and the one-time secrets setup. The
[download page](https://pickleball-screensaver.pages.jdtechprojects.net/) is
served by GitHub Pages from [docs/](docs/) and always points at the latest
release.
