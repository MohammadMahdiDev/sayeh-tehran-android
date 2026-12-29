# Phone tests (owner, Huawei with Adreno)

What the owner saw when testing each build on his phone. Only the owner tests on the phone; nothing
here was tested by anyone else. Newest first.

## Checklist for build 429 (commit 9cf2bea, run 429 green; not tested on a phone yet)
- [ ] Stats line on foot at the tower: physics and «cars» ms against build 428 (15.4-18.0 / 5.7-5.8 ms). Far street cars no longer get a physics callback on ticks they skip (CI: 7739 callbacks saved in the square scene).
- [ ] Far traffic moves as before (no freezing or jumping cars in the distance; cars near you unchanged).

## Build 428 (commit c2d923e), 2026-12-29 (owner, two screenshots on foot at the tower, res 0.60, day; no driving screenshot, no words)
- Path in front of the tower: FPS 48, 20.8 ms, max 28, draw 95 (3D+shadow 85, HUD 10), tris 201k; cpu worst 13.2, physics 15.4 (obj 64, pairs 1, ticks/s 30), render 5.2 ms; script cars 5.8 ms.
- Lawn beside the tower: FPS 44, 22.7 ms, max 29, draw 137 (3D+shadow 127, HUD 10), tris 251k; cpu worst 20.4, physics 18.0 (obj 70, pairs 1, ticks/s 30), render 2.7 ms; script cars 5.7 ms.
- RAM 310-311 MB, VRAM 604 MB (tex 462). Tutorial arrow not visible in either shot.
- Driving (two more screenshots, res 1.00, courier job to Tehran University): 69 km/h: FPS 58, 17.2 ms, max 22, draw 245 (3D+shadow 194, HUD 11), tris 339k; physics 9.2 (obj 28, pairs 1), render 3.1 ms; cars 1.8, stream 1.2 ms. Standing: FPS 59, 16.9 ms, draw 167, tris 197k; physics 11.3 (obj 54, pairs 1), render 3.9 ms; cars 3.5 ms. RAM 326-329 MB.
- Reading: 64-70 active bodies with one collision pair is a cheap physics step, so the 15-18 ms is mostly the scripts that run per physics tick (cars 5.7 ms per frame is about 8 ms per tick at 44 FPS / 30 ticks) plus something in the step that is not body count (static shapes near the tower, ray queries, the player's move_and_slide). Next: split physics into script and engine step on the stats line and in BENCH, then cut the cars' per-tick cost near the player.

## Checklist for build 428 (arrow, crashes, streaming, physics stats; not tested on a phone yet)
- [ ] Screenshot of the stats line on foot at the tower and driving: the cpu line now shows physics (obj, pairs, ticks/s).
- [ ] Fewer hitches when new streets load (stream_cross in-frame step 5.6 -> 2.0 ms on CI).
- [ ] Tutorial arrow: see-through and smaller, shown only while you head the wrong way.
- [ ] Crashes: a hit car slides sideways only briefly, rolls on along its length and eases to a stop; an off-centre hit turns your own car a little.

## Build 423 (H2, Godot 4.4.1), 2026-12-29 (owner, two screenshots, res 0.60, day)
- Owner: movement smoother, turning better, traffic much better; crashes still look mechanical; the tutorial arrow is very annoying.
- Driving off the square: FPS 52, 19.2 ms, draw 174 (3D+shadow 98, HUD 10), tris 178k; physics 9.7, render 2.1 ms; script cars 2.9 ms.
- On foot at the tower: FPS 47, 21.3 ms, draw 137 (3D+shadow 127, HUD 10), tris 244k; physics 17.5, render 3.6 ms; script cars 5.6 ms.
- Against 420 (res 1.00, night): FPS 34-38 -> 47-52, cars 8-9 -> 2.9-5.6 ms. Physics at the tower still 17.5 ms (next to look at).

## Checklist for build 423 (commits 1690d93, acf861a, 0afca35, Godot 4.4.1, not tested on a phone yet)
- [ ] H2: physics at 30 ticks with interpolation. Stats line at Azadi: physics and «cars» ms should be about half of build 420 (16.0 / 9.0 ms); FPS higher.
- [ ] Driving, walking and cars look smooth (no stutter, no shaking camera, no streaks when a car is placed).
- [ ] Turning and roll-overs feel the same as 420; getting in and out of a car as before.

## Build 420 (commit 1ee1f2b, Godot 4.4.1), 2026-12-29 (owner, two screenshots at Azadi, night, res 1.00)
- Owner: grip better (2.2x), traffic OK.
- Park lawn: FPS 34, 29.4 ms, draw 131 (3D+shadow 120, HUD 11), tris 208k; cpu worst process+draw 12.0, physics 16.0, render 3.1 ms; script cars 9.0 ms.
- At the tower: FPS 38, 26.3 ms, draw 161 (3D+shadow 150, HUD 11), tris 234k; physics 12.6, render 5.4 ms; script cars 8.1 ms.
- Reading: the phone is CPU-bound on physics and the cars' scripts, not on drawing -> H2 (30 physics ticks with interpolation, run 421+).

## Godot 4.7.2 trial (run 412, branch try-godot-4.x), 2026-12-29
- Owner: did not run on the phone (ALI-NX1 / Adreno 710).
- 4.6.3 (run 413): did not run either. 4.5.2 (410): did not run. 4.4.1 (409): runs. main moved to 4.4.1 (run 416 on).
- Build 417 (grip 1.5x): owner: all cars still turn too little at speed -> 2.2x (run 419).

## Checklist for build 420 (commit 1ee1f2b, Godot 4.4.1, not tested on a phone yet)
- [ ] Opens and plays on Godot 4.4.1 (no crash, no new shimmer).
- [ ] Every car turns clearly more at speed (grip 2.2x); no new roll-overs in plain turns.
- [ ] Traffic: no car jumps sideways mid-street.
- [ ] Pause menu (debug): «کپی آمار» puts the stats line in the clipboard.

## Checklist for build 414 (commit b394fc1, not tested on a phone yet)
- [ ] Pause menu → garage: an owned car's engine row shows its name, three gold segments, the pull and the price; the button works and the row updates.

## Checklist for build 408 (commit 105a5de, not tested on a phone yet)
- [ ] People's shadows: only people within about 25 m cast a shadow; no popping that bothers the eye.
- [ ] Draw calls at Azadi on high (stats line) lower than before, HUD still under 20.

## Godot trial APKs (branch try-godot-4.x, not tested on a phone yet; links in Issue #1)
- [ ] 4.7.2 (run 412) opens and plays without a crash. If it crashes: 4.6.3 (run 413), then 4.5.2 (410), then 4.4.1 (409).

## Checklist for build 403 (commit 4a398b3, not tested on a phone yet)
- [ ] Driving: the three-dot tools button opens radio, horn and camera, and closes after 5 s; at most 10 buttons on screen.
- [ ] «برگرداندن ماشین» appears only when the car is stuck or wrecked.
- [ ] HUD draws (stats line) still under 20 while driving.
- [ ] Road asphalt and sidewalk slabs (Poly Haven) look right at street level and from the air; no shimmer.
- [ ] Resolution setting 0.60 / 0.70 / 0.80 is saved and the default looks as before.
- [ ] Fragile, hot food and three-parcel jobs: pay drops with hits / time; drops in any order.
- [ ] No «دو برابر انعام» button anywhere (Store is off).
- [ ] Stats line shows "stats: jobs … failed … play … min  return days …" and the numbers grow.
- [ ] Traffic: no car stands still mid-street for long with nothing in front of it.

## Phone info, 2026-12-24
- Owner's phone: Android 15, arm64.

## Build 291? (commit 263c7e0, park and neighbourhood pack), 2026-12-24 (owner screenshots, build number not stated)
- Eram Park (by the lake, Ferris wheel): FPS 30 (low quality cap 30), 33.3 ms, draw 170 (3D+shadow 77, HUD 22), tris 83k, res 0.60; cpu worst frame 21.0 ms, physics 5.6, render 4.2.
- Ekbatan (playground between towers): FPS 30, draw 204 (3D+shadow 119, HUD 21), tris 172k, res 0.60; cpu worst 19.1 ms, physics 7.8, render 4.6.
- FPS sits on the 30 cap, so it hides headroom; HUD 21-22 draws is over the 20 rule. Before-numbers (283) not yet given.

## Build 278 (commit a931efc, Godot 4.3 GL, render test r6), 2026-12-24
- Opens on ALI-NX1 / Adreno 710. Owner: a little lag, but OK.

## Build 277 (commit d600a1c, Godot 4.8 GL, render test r5), 2026-12-24
- Did not open on ALI-NX1 / Adreno 710 in any of 3 starts, even with every render key off (adjust, sky, fog, tex, msaa, skybg, scale, shadow).
- Trace: renderer gl_compatibility, copy shader link error before boot: no; last step "ui and player" at 4148 ms (100 MB, gpu 291 MB), before "first 3D frame drawn".
- Owner: back to Godot 4.3 -> 10ca (build 278).

## Build 274 (commit 8803117, Godot 4.8), 2026-12-24
- Phone ALI-NX1, Adreno 710, OpenGL ES 3.2 V@0615.98, Android 15. The game did not open.
- Previous run's trace: "copy shader link error before boot: yes" (engine's CopyShaderGLES3 at renderer start);
  last step 4575 ms "tex mehrabad_glass_base.png" (108 MB, gpu 299 MB), then nothing: died while putting
  the Mehrabad terminal's glass material on, not out of memory.
- Log: CylinderShape3D radius/height and SphereShape3D radius negative (twice each).
- Second run started in safe mode (models off, render r4 off: adjust,sky,fog,tex,msaa); loading at ~40% in the photo.

## Builds 271 and 272, 2026-12-24
- Build 271 (6c92725, Godot 4.8): the app closed right at launch. -> 272 went back to 4.3; 10bw returns to
  4.8 with an earlier boot trace (shown on the next start's loading screen), safer sky-reflection and
  specular settings, and the render safe-mode test restarted (r4, now also MSAA). Cause not confirmed.
- Build 272 (6123914, 4.3) HUD: FPS 51, script 17.9 ms (listed parts ~3.5), worst frame 5.0 ms in cars,
  walkers 1.2, draw 197, tris 313k. -> 10bw: the "script" figure is Godot's process time, which also holds
  the draw submission; the HUD now shows game vs engine+draw. Lag fixes in 10bw.

## Build 205 (commit 1b8b901), 2026-12-23
- Graphics levels now make a difference. At Azadi Square, standing still: low ~30 FPS (its cap), medium
  ~30, high ~25. Driving fast: high up to ~47, low stays ~30 (cap).
- HUD on high at the square: FPS 24-26, 38.5-41.7 ms; cpu script ~17 ms, physics 6.0-7.3 ms, render
  4.2-7.8 ms; draw 181-198 (HUD 15-18), ~800k tris, res 0.60. Script time is the biggest cost. Open
  (stage 2-3).
- Some street cars drive on the left (English lanes). -> 10z: right-hand lanes on divided avenues.
- The cpu line shows the script figure in Persian digits mixed with Latin ones. Open (small).

## Build 192 (commit 37a68d3), 2026-12-22
- Lag: not much, but could be smoother. Open (performance).
- Graphics level (automatic / low / medium / high): no visible difference between the levels. Open: the
  levels only change sun shadows and MSAA; they need a stronger, visible spread.
- City looks more natural, but far too few people and cars in it. Open (density).

## Build 188 (commit 6b54495), 2026-12-22
- Muse building models (Phase 10l): buildings look better (two screenshots: apartments, supermarket, Ekbatan-style tower).
- Trees in the middle of Enghelab Square are gone (as wanted).
- Overall the game is better. Lag not reported.

## Build 179 (commit 37c3403), 2026-12-22
- Day/night speed: owner chose one game hour = 2 real minutes. -> 10h: DAY_S 2880 (48 min day).
- Cars parked along the streets cannot be got into. -> 10h: the one by the player is swapped for a real Car.
- Between Azadi and Enghelab squares the middle of the street is full of trees. -> 10h: no street furniture
  or parked car on another road's asphalt (dual carriageways).
- Enghelab Square does not exist at all. -> 10h: rebuilt at the real junction (Enghelab/Azadi x Kargar).

## Build 178 (commit 1fb0971), 2026-12-22
- Car lamps: look OK now (on the body).
- Parked cars have their lamps on at night; they should be off. Open.
- Day/night cycle is much too fast. Open.
- Wants the time of day shown at the side of the screen (open-world style clock). Open.
- The game lags a little more than before (five new cars). Open (performance).
- Icon buttons in place; settings is still a wide pill at the bottom centre. Minimap is round. Open (task 4, part 2).
- Alborz mountains are cut in half: on the right of the horizon a flat cream wall shows instead of the mountains. Open.

## Build 170 (commit b7c095a), 2026-12-22
- Bicycle: the kickstand stays down while riding. -> 10e: the stand is split off the frame mesh at load
  (bicycle and motorbike 125) and shown only while parked.
- Car lamps: still apart from the body and separate from it; when the car rocks left and right the lamps
  stay fixed on the screen. Worst current problem. -> 10d: lamps are children of the body node (or the
  bike's Lean pivot), placed on the model's own lamp surfaces; the model's headlamp glass glows at night.
- None of the new cars (Logan, Xantia, Zamyad, 206, 206 sedan) are in the game. -> 10f: all five imported
  (assets/cars_v2), in traffic, the parked rows and rideable.
- Buttons are still not in an open-world (GTA-like) style. Open (task 4).

## Build 169 (commit ae30ec4), 2026-12-22
- Benz 190 body: fixed (was only wheels).
- Head/tail lamps still stand slightly off the body. -> 10c: lamp face at the most recessed point.
- Arash on the slope round the square (Azadi plaza): stands and runs hunched forward, knees bent.
  -> 10c: grounded pose on the podium, floor snap on slopes.
- Brake lamps should get brighter when braking, day and night; brakes should be stronger overall.
  -> 10c: brake lamps, BRAKE 16 -> 22.
- University of Tehran gate: only a few columns, no real gate. Open (needs a proper gate model).
- Laleh Park trees: green "balloons" not attached to the ground. -> 10c: chenar trees with trunks.
- New cars (Logan, Xantia, Zamyad, 206, 206 sedan): not in the game yet (not imported). Open.
- Street names do not match the real streets and the city is much smaller than real (map is 1:5). Open.
- Some lag; wants it as smooth as Mamouli Davandeh. Open (checklist: performance).

## Build 168 (commit 74f456c), 2026-12-22
- Porsche 930: great.
- Benz 190: body not shown, only wheels. -> fixed in 169.
- No white reversing lamps when reversing. -> added in 169.
- Bicycles cannot be ridden. -> rideable in 169.
- Lamps stand off the body; game lags a little. -> 169 / open.

## Build 167 (commit 4c0e414), 2026-12-22
- The road round Azadi Square was two-way; it is one-way. -> 168: route graph one-way.
