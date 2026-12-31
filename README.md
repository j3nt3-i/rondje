# Rondje

Personal iPhone app that puts structured runs in the Workout app on Apple Watch, using WorkoutKit's `WorkoutScheduler`. Workouts belong to a goal ("doel" in the app, stored as an event: a race with its training schedule). Rondje trains for one goal at a time and opens straight on it: the goal at the top, over a full-width running photo that fits the kind of goal (trail, 5 or 10 km, half, marathon, starting out, getting fit, any other race), blurring into black at the bottom, then the next workout and every workout by week. To try something out without losing your goal, pick Alleen uitproberen when you start a new goal. The trial goal then shows instead of yours, nothing of it goes to the Watch, and Terug naar je plan throws it away and brings your own goal back as it was. A new install starts empty, with a welcome screen.

The app speaks Dutch and English and follows the iPhone's language (other languages get Dutch). Texts live in `WatchPlanner/Localizable.xcstrings` with Dutch as the source. Typed workouts, pasted plans and chat answers are read in both languages, whatever the app language is.

With a free Apple ID the app expires after 7 days. Run the commands below to rebuild and reinstall. Your events survive a reinstall; they live in `events.json` in the app's Documents folder.

## Set up on a new Mac

You need Xcode 27 and [XcodeGen](https://github.com/yonaskolb/XcodeGen). The Xcode project is generated from `project.yml` and is not in the repo.

```bash
brew install xcodegen
```

Signing is per person. Your team and bundle id go in `Local.xcconfig`, which git ignores:

```bash
cp Local.example.xcconfig Local.xcconfig
```

Fill in two values there:

- `BUNDLE_ID`: any id nobody else uses, for example `nl.yourname.rondje`.
- `DEVELOPMENT_TEAM`: your Apple team id. A free Apple ID works, also for Apple Health. To find the id: sign in at Xcode > Settings > Accounts, run `xcodegen generate`, open `WatchPlanner.xcodeproj`, and pick your team under Signing & Capabilities. Then read it back:

```bash
grep -m1 DEVELOPMENT_TEAM WatchPlanner.xcodeproj/project.pbxproj
```

Generate the project again after every change to `project.yml` or the config files, and after adding or removing a Swift file:

```bash
xcodegen generate
```

Then open `WatchPlanner.xcodeproj`, choose your iPhone and press Run. Or use the commands below.

## Rebuild and reinstall

If Xcode is not in `/Applications`, point the tools at it first:

```bash
export DEVELOPER_DIR="$HOME/Downloads/Xcode.app/Contents/Developer"
```

Find your iPhone's identifier (connect and unlock it first):

```bash
xcrun devicectl list devices
```

Build and sign, with your own identifier in place of `PHONE_ID` (this also renews the 7-day profile):

```bash
xcodebuild -project WatchPlanner.xcodeproj -scheme WatchPlanner -destination id=PHONE_ID -derivedDataPath build -allowProvisioningUpdates -allowProvisioningDeviceRegistration build
```

Install:

```bash
xcrun devicectl device install app --device PHONE_ID build/Build/Products/Debug-iphoneos/WatchPlanner.app
```

## Reminders

Under the menu, Herinneringen turns on a reminder on the morning of each run of your goal (07:30 unless you pick another time), and one the evening before the race. Each kind of run has its own set of lines, and the day picks one, so you rarely see the same one twice in a row. A run with a route gets a Bekijk de route button. Once your goal has runs (and the Apple Health question is answered), a sheet explains once why Rondje would like to send reminders, before the iPhone's own question. Niet nu, or swiping it away, means it does not ask again. If you said no to the iPhone before, which then never asks again, its button opens Rondje's notification settings instead. A goal you are only trying out reminds you of nothing.

## Rondje on the Watch

The iPhone app carries a small Watch app (target `RondjeWatch`, sources in `WatchApp/`). It only shows routes: the route of your next workout that has one, on a map with you as a white arrow. It follows you from above, turned to your running direction (standing still, to where the Watch's compass points), with you a little below the middle so you see what comes. Your arrow and the map glide evenly between GPS fixes. A drag lets go of following at once and keeps the map as it is; the whole route button then appears bottom left, and follow me bottom right is lime while it follows you; tapping it then lets go too. Without a location after a few seconds, a small note says Rondje is still looking (never in the simulator, which often has none). The crown zooms, also while following. The time stays, as the Watch always shows it. You run in Apple's Workout app as usual and open Rondje on the Watch to see the way. Which route: it opens on the first workout from today on that has a GPX route and that Apple Health does not show as done yet. The list button top left, always there, shows your coming workouts with a route (up to 8) with day and route name, to look at another one; tapping the next one again goes back to following the plan. The iPhone sends them over by itself whenever your plan, your runs or a route name change; the Watch keeps the last one, so it also works without the iPhone nearby. Your location is only shown, never stored.

To install it on a real Watch once:

1. In Xcode: Settings > Accounts, sign in with your Apple ID. The command line cannot make the Watch app's signing profile without it.
2. Keep the Watch paired, unlocked and near the Mac and iPhone. In Xcode, Window > Devices and Simulators should list it. Turn on Developer Mode on the Watch (Settings > Privacy & Security > Developer Mode); it restarts.
3. Build and install the iPhone app as above. The Watch app comes with it; if it does not show up, install it in the Watch app on the iPhone, under Rondje.

## First install on the phone

1. Instellingen > Privacy en beveiliging > Ontwikkelaarsmodus aan (phone restarts).
2. After installing: Instellingen > Algemeen > VPN en apparaatbeheer > your Apple ID > Vertrouw.

## Adding workouts

Scrolling down hides the keyboard.

Write workouts the way you would say them. The app reads the text with its own rules first (instant, offline). When the rules fail, or leave numbers they could not place, Apple Intelligence (on device, iOS 26+, when turned on) rewrites that part to the short format and the rules check it again. Workouts read this way are marked in the preview. Nothing is saved before you confirm.

- **One workout**: open an event, tap `+`, pick a date and describe it, for example `10 min inlopen, 5 keer 3 min hard met 2 min rust, uitlopen`.
- **A new goal**: on the welcome screen "Nieuw doel", or in your goal `...` > "Nieuw doel". The new goal replaces the old one once you make it: the old goal and its workouts go, also from the Watch. Stopping the chat halfway keeps the old goal. Rondje asks in a chat: one question at a time in bubbles, your answers on the right (tap one to change it). Questions with fixed choices show suggested answers in the chat; the trail, the big day and runs per week are just typed. The keyboard stays open. Type ("13 december", "half december", "volgende week zaterdag", "een keer of vier", "15 km, 400 hoogtemeters", "1:55"). When the rules do not understand a typed date, count or trail, Apple Intelligence tries (only those three, small tasks). Each question starts with a short reaction to your previous answer. You can correct an earlier answer at any point ("oeps, het is eigenlijk 15 december", "eigenlijk 4x per week", "het heet eigenlijk Kerstloop"); Rondje changes it and carries on. It asks the name (with quick picks), the big day (or none), and how to make the schedule: with AI, paste it yourself, or later. With AI it asks runs per week, current level, aim and wishes with big choice buttons, builds the prompt, then walks through copy, open Claude, ChatGPT or Gemini, and paste. It ends with an overview of the workouts and "Maak doel". For your own race (Anders, namelijk) the prompt asks the AI to look up the race's date, distance and elevation. Trailrun gets its own page for distance and elevation.
- **No goal yet**: the home screen is a three-page carousel (goal, schedule, Watch) with illustrations and a "Nieuw doel" button. An empty goal offers "Plak een schema" and "Training toevoegen".
- **Change the whole schedule**: in an event, `...` > "Wijzig schema" shows every workout as readable text ("1 dec 2026: Heuvels", "Warming-up 15 min in zone 2"). Edit it or paste a new schedule over it; the preview lists what is new, changed or gone. Saving keeps the name and race date and updates the Watch; a loader shows while the text is read and while the Watch is updated.
- **A route**: in a workout, "Voeg een route toe" shows your routes and "Uit Bestanden" for a new GPX (Strava, Komoot, Garmin). Every GPX you add stays in your routes, also after "Haal route weg", so you can use it again for another run. The same file is kept once. Swipe a route in the list to the right (or hold it) to give it your own name; the workout shows it as "Route · name". Swipe left to delete it; it then also goes from the workouts it is on.
- **Change a workout**: open it and tap "Wijzig". The form opens with the date, name and the workout in the short format. If the old version was on the Watch, it is replaced.
- **A pasted schedule**: Dates (`1-12-2026`, `2026-12-01`) or day names (`Dinsdag: ...`, under `Week 2`) both work; with day names you pick the Monday week 1 starts. Event names must be unique.
- **Edit with Claude**: in an event, `...` > "Kopieer als tekst" gives the whole schedule in the short format.

What it understands:

- Warm-up: `inlopen`, `warming-up`, `warm`. Cool-down: `uitlopen`, `cooling-down`, `naar huis`, `in- en uitlopen 2 km`.
- Repeats: `5 keer`, `5x`, `5x3 min`, `6 versnellingen van 20 sec`, with the rest after `met`, `/` or in the next part (`2 min dribbelen ertussen`). The count may also come after the steps (`3 min hard, 2 min zacht, herhaal 3x`, `en dat 4 keer`) or before them on its own line (`herhaal 5x:`).
- Units: sec, min, uur, kwartier, half uur, km, m, meter, mijl/mile, 5k. Number words like zes, tweemaal, vierhonderd.
- Zones: `z2` or `zone 2`, or from words: rustig/duurloop 2, tempo/racetempo 3, stevig/hard/drempel 4, sprint 5.
- Lines without time or distance (rest days, notes, intros) are skipped. Markdown and bullets are ignored.

The short format the app writes:

```
Zevenheuvelenloop
tijd 07:00

2026-12-01 Di intervallen
warmup 10 min z2
5x 3 min z4 / 2 min z2
cooldown
```

In an event, a workout says "Op Watch" on its day once it is scheduled (the Watch shows a scheduled workout in the Workout app on its own day; the Watch app on the iPhone lists the coming 7 days), and "Bij workouts" when it was added without a date. The workout's own screen says whether and when it shows up. Swipe a workout left for "Op Watch" or "Van Watch". In an event, `...` > "Zet alles op Watch" adds every upcoming workout next to what is already there.

A workout with a GPX route, or one you ran when Health has where, has its map behind the top of the page, like Apple Fitness: the page slides up over it, and the map blurs and darkens as you scroll. A tap on the map, or the map button top right, grows that same map to the whole screen while the page slides away under it, and the cross shrinks it back, with the heights along the route in a panel at the bottom (the planned route's, or else the ones your Watch measured); the panel is a pane like the ones in Maps: drag its grip between one line, the chart and a tall chart (a tap on the line switches between the first two), and its bottom corners follow the screen's on iOS 26 and later. Without a route there is still Voeg een route toe, and the kind of run stands big and soft behind the page instead of a map, blurring as you scroll just like the map. Below the map: name and day, then Wat ga je doen with the steps and the description (cut to a few lines, Meer shows all), then Resultaat once Health has the run, then the route's numbers. While the full map is open, Rondje remembers it for 3 hours: leave the app or let iOS close it during a run, and it opens on that map again, following you if you were. Closing the map with the cross forgets it. Only which workout is kept, never where you are.

In a workout, "Voeg toe aan je workouts" opens Apple's preview; adding there puts it straight in your own workouts on the Watch, without a date. Apple does not tell the app whether you tapped add, so closing the preview counts as added and the list shows "Bij workouts". Tap "Weg" in the workout to undo.


## Apple Health

Rondje only reads from Apple Health and stores nothing of it. Without permission everything else works as before.

- **Ticking off**: in your goal, "Koppel Apple Health". A planned workout gets a tick when Health has a run for it: exactly when you started it from Rondje on the Watch, otherwise any run on that day.
- **Where you ran**: on a workout with a GPX route that you did, the map shows the route your Watch recorded (white) over the planned route (lime). Read from Health when you open the workout, never stored. Phones that connected Health before this get a "Laat zien waar je liep" button once, for the extra permission.
- **Your level in the chat**: at the question about your level, Rondje says what Health shows (runs and km in the last 4 weeks, longest run in 3 months, average pace, VO2max). Only after "Klopt" does it go into the prompt.
- **After the big day**: once your race day is behind you (or it is today and Health has your race), Rondje opens a finish story once and keeps a Gefinisht card on top of your goal. Like a story on social media, in the app's own look (black, the goal's colour, lime): full-screen cards that move on by themselves, with bars on top; tap right for the next card, left for the one before. Confetti shoots up from the corners at the start and when you beat your aim. The cards: you did it, on the goal photo; the road there, one smooth line of how far you ran each week (the build-up, the top week and the easing off before the race), which a dot runs along while the distance counts up and the week it is in shows under it, ending at the finish flag with three numbers below (runs, time, longest run); your time (the longest run on race day), under the line of the route you ran when Health has it; your aim, as a race on two lanes between you and your aim time; a short story that Apple Intelligence writes on your iPhone, or a plain one without it; and a last card that offers a new goal or plays it again. Your aim time is kept with the goal: from the chat (when you typed one, like 1:55 or onder de 2 uur) or under Wijzig naam en datum. Without an aim time the story leaves that card out. With VoiceOver the cards wait for you; with Reduce Motion there is no confetti and nothing moves. In test builds, `...` > Test de finish shows it with made-up numbers. The story is in `FinishView.swift`, its pieces in `FinishParts.swift`, the facts in `Finish.swift`.

## Check that it worked

- On the Watch: open the Workout app. At the top there is a block for this app (Rondje) with today's workout; each scheduled workout appears there on its own day. To see later ones on the Watch: tap the three dots on Rondje, then View More; they are under Upcoming. The Watch app on the iPhone shows what is scheduled for the coming 7 days.
- In the app: each workout in an event shows "Toegevoegd" or "Op Watch" once the iPhone handed it to WorkoutKit. The app cannot see the Watch itself.
- Keeping the Watch in line: each time the app opens, and after every change, it compares what WorkoutKit has scheduled with your plan (`WatchTidy.swift`, `ScheduleService.tidy`). Workouts of earlier days and workouts that are no longer in your plan come off, and an older version of a workout makes way for the current one. The app remembers a fingerprint of what it last scheduled per workout to spot older versions. In your goal, `...` > "Maak Watch leeg" takes everything the app scheduled off the Watch; your schedule in the app stays. Workouts you added to your own workouts through Apple's preview live in the Workout app itself and can only be removed on the Watch.
- If nothing shows up: keep the Watch unlocked and near the iPhone, check the Watch runs watchOS 10 or later, and check that scheduling is allowed in the Watch app on the iPhone (Workout settings).

## Photos

The goal photos are free photos from [Unsplash](https://unsplash.com/license), in `WatchPlanner/Assets.xcassets/Goal*.imageset`. Swap one by replacing its JPG; `GoalStyle.photoFocus` in `Theme.swift` says where the runner stands, so a narrow screen keeps them in view.

To try photos first, use a test build (anything built with the commands above): the goal's `...` menu has a Fotolab. Pick another kind of goal to see its colour and photo, or Kies een foto… to put a photo from your library on top of the goal, and say whether the runner stands left, in the middle or right. Nothing is stored; reopening the app shows your own goal again. The Fotolab is left out of release builds.

- Trail: [Alban Rozes](https://unsplash.com/photos/DhGC1dVw0Tg)
- 5 or 10 km: [Leo_Visions](https://unsplash.com/photos/eyJiMHku7mw)
- Half marathon: [Leo_Visions](https://unsplash.com/photos/0jCKnLwZJQo)
- Marathon: [Shengpengpeng Cai](https://unsplash.com/photos/cpPteaD54nk)
- Starting out: [McCarthy Beckan](https://unsplash.com/photos/a6FHROHuQ9o)
- Getting fit: [Mika Ruusunen](https://unsplash.com/photos/8hEUyaYfcoE)
- Any other race: [Venti Views](https://unsplash.com/photos/I1EWTM5mFEM)
