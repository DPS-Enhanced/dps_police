# dps_police

Police for Qbox servers on FiveM for GTAV Enhanced.

## Credit

This is a port of [qbx_policejob](https://github.com/Qbox-project/qbx_policejob) by the Qbox
Project, taken from its `main` branch at commit `7fa438f` (2026-09-26). Their code is the base of
this resource, and it is licensed GPL-3.0, as this resource is.

## What it does

- On and off duty, job vehicles and helicopters. The armory and the evidence locker are not in
  this resource: they are left to ox_inventory.
- Handcuffs (as an item or a command), soft cuffs, escort, search. Soft cuffs can be wiggled out of:
  one try, as they go on. Hard cuffs cannot.
- Evidence: bullet casings, blood drops, fingerprints, gunshot residue, evidence bags.
- Fines, speed radars, plate flags, impound and depot.
- Jail, ankle tracker, security cameras.
- Road objects: cones, barriers, signs, lights, spike strips.

**It works for every law enforcement job, not only `police`.** Any job whose `type` is `leo`
counts. With `dps_jobs` that is LSPD, BCSO, SASP, FIB, DOC, DFW and the Coast Guard.

## Cop car trunks

The game's own traffic police cars are locked to players and cannot be stolen (dps_vehiclekeys).
Their trunk can still be broken into:

- Stand at the trunk of a traffic `police`, `police2`, `police3`, `sheriff` or `sheriff2` and
  choose **Break into trunk** on the eye. You need a lockpick.
- Pick the lock (the dps_minigames lockpick, or the ox_lib skill check without it). Fail, and the
  lockpick can break.
- Then a few seconds searching. Every trunk holds one or two boxes of police ammo (9mm, shotgun
  shells, sometimes rifle rounds). About one trunk in ten also holds a police gun: a combat pistol
  most often, a pump shotgun less, a carbine rifle rarely.
- A trunk is empty after one robbery. A new traffic car has a new trunk.
- Half the time the break-in sends "Police vehicle broken into" to on-duty officers, and always
  when an officer is sitting in the car.
- A player officer's own car (one a script made) is never offered.

What is inside and how often: `copTrunk` in `config/server.lua`. Which cars, the item, how hard
the lock is: `copTrunk` in `config/shared.lua`. Not yet seen in game.

## Police helicopter

Works in any helicopter listed in `config/shared.lua` (`heli.models`), for an on-duty officer.

| Key | What it does | Who |
| --- | --- | --- |
| E | Camera on and off | anyone aboard |
| Right mouse | Normal, night vision, thermal | camera |
| Scroll | Zoom | camera |
| Space | Let go of a locked vehicle | camera |
| G | Drop a marker where the sight is | camera |
| Z | Next marker kind | camera |
| L | Spotlight follows the camera | anyone aboard |
| F7 | Display: everything, street only, sight only | camera |
| H | Spotlight on and off | pilot, co-pilot |
| J | Hover: hold height | pilot |
| K | Super hover: hold position | pilot |
| X | Rappel | rear seats |

G, Z, L, F7, J and K are key bindings. A player can change them in the game's settings under
Key Bindings, FiveM. They do nothing outside a police helicopter.

- **Camera.** It opens only once the helicopter is 1.5 metres off the ground (`minHeight`). The
  same goes for the rappel.
- **Lock.** Hold the sight on a vehicle until the scan bar fills. The card shows model, plate,
  speed and street, and the GPS is set to the vehicle.
- **Plate scan.** Three seconds after the lock, the server reads the plate and checks it against
  the flagged list. The card shows Clear or Flagged. A flagged plate raises a 10-60 call on the
  dispatch board, at most once a minute for each plate.
- **Markers.** Suspect, Officer down, Perimeter or a plain marker. Every on-duty officer sees a
  pillar of light in the world and a blip on the map for 60 seconds. One officer can have four
  down at once.
- **Spotlight.** Its state is kept on the helicopter, so a player who arrives later sees it too.
  With follow on, the light points where the camera looks.
- **Hover.** Hover holds height and leaves steering to the pilot. Super hover holds the helicopter
  still, and only engages below 6 mph. Both stop when the pilot leaves the seat or the helicopter
  is damaged.

Every one of these is checked by the server: the officer is on duty, sits in a police helicopter,
and the marker, light or scanned vehicle is within 700 metres of it.

All of it is set in `config/shared.lua` under `heli`: the helicopters, each feature on or off,
the times and the default keys.

## What we changed from qbx_policejob

- **Fines go to the city (0.7.2).** A fine, a bill and a speed camera fine are paid into the
  city's account, `city`, through [dps_core](https://github.com/DPS-Enhanced/dps_core). Before,
  they went to the officer's own department. Fines are the city's income, and a department lives
  on the budget the city gives it. The department that gave the fine is written into the reason on
  the statement. If the money cannot be banked, the player still gets it back. Since 0.7.3 that
  holds for a bill and a speed camera fine too: before, only `/fine` gave the money back.
- **The server keeps the cuffs (0.8.0).** A player's own game used to say when it was free, so a
  changed game could leave any cuffs at any time. Now `server/cuffs.lua` decides. Wiggling out of
  soft cuffs stays: one try, within 30 seconds. Nobody can use handcuffs on themselves to get free,
  and being jailed takes the cuffs off. The net event `police:server:SetHandcuffStatus` is gone.
  Not yet tried in game.
- **The count of police on duty is right after somebody leaves (0.7.5).** It stopped with an error
  when a player id was free, and then stayed as it was until a restart.
- **The evidence loops sleep (0.7.4).** Both ran every frame for everybody. The shot watcher now
  runs every frame only with a gun in hand, and the pick-up hint only with evidence in reach.
  Otherwise both look five times a second. Not yet seen in game.
- **Every prompt is drawn by the library, in the DPS look (0.7.1).**
  - The security camera's "close" key was the game's own button bar. It is a key hint now.
  - Evidence on the ground showed its pick-up key as floating text in the world. It is a key
    hint now, and two pieces in reach show as two lines.
  - Placing and removing cones, barriers and spike strips used a bar while everything else used
    the ring. All of them use the ring now.
  - The garage and impound menus say "Take out" on the row in focus.
- **The helicopter gained markers, a plate scan, hover and a light that follows the camera
  (0.7.0).** See Police helicopter above.
  - The spotlight no longer sends an event to every player on the server each time it is switched.
  - The camera looks for a vehicle under the sight five times a second, not every frame.
  - The camera and the tools now need an on-duty officer. Before, anyone with a police job could
    use them off duty.

- **The three screens are redrawn in the DPS look (0.6.0).** The security camera feed, the
  helicopter camera and the fingerprint scanner use the same faces, colours and blocks as the HUD.
  - The helicopter camera shows a scan bar under the sight, and a card with model, plate, speed
    (in mph) and street once a vehicle is locked.
  - The fingerprint scanner is a small box: the ID, a Scan button, Esc to close.
  - Nothing is loaded from the internet any more. The fonts ship in `html/fonts`. Before, the
    screens fetched Bootstrap, jQuery and a font from other sites each time they opened.
  - 1.4 MB lighter: the scanner photo and the Vue library are gone.

- Fines no longer need a banking script. Before, a server without `Renewed-Banking` threw an error
  after the player had already been charged. Now the fine is taken either way, and it is banked to
  the department only if `Renewed-Banking` is running.
- **Security fixes (0.1.1).**
  - The helicopter camera and the fingerprint scanner now write what they show as plain text.
    Before, a crafted number plate could run code in the screen of the officer looking at it.
  - Fingerprint scans are checked by the server. Only an on-duty officer can start one, only on
    someone standing next to them, and the result goes only to the two players in that scan.
    Before, any player could open the scanner on any other player.
  - The screen ignores messages that are not its own.
- **Taking a player's cash is checked by the server (0.1.2).** Robbing a player and seizing a
  suspect's cash both move all of that player's cash. Before, the server checked only that the two
  players were standing close: any player with a changed game could take anyone's cash. Now:
  - Seizing cash needs an on-duty officer.
  - Both need the other player to be cuffed, dead, or have their hands up. The server reads that
    itself and does not take the asking player's word for it.
  - Both refuse a request aimed at yourself, at a player in another world, or repeated within five
    seconds.
  - The money bag or the cash is only handed over if the cash really left the other player.
- **Every call to police goes to the dispatch board (0.2.0).** Before, each alert sent its own
  message straight to officers' games and nothing reached the board. Now a 911 call, an alert
  another script asks for, a flagged plate and an officer going down all take one road. Each
  lands on the board through [dps_core](https://github.com/DPS-Enhanced/dps_core), and each
  on-duty officer still gets a notice and a map blip.
  - **A call is always where the caller is.** Before, a player's game could name any player as the
    place of the call.
  - **The words are cleaned.** What a player types reaches officers' screens as plain text only.
  - **Calls cannot be flooded.** One 911 call every 30 seconds for each player, and limits on the
    others.
  - **A flagged plate is checked by the server** against its own list before a call goes out.
  - **An officer going down raises a call by itself,** at top priority. The server writes it from
    its own record of who the officer is. Before, nothing on a DPS server raised this call at all.
- **Police reports what it does (0.3.0).** Each fine, jailing, cash seizure and impound is
  reported once to [dps_core](https://github.com/DPS-Enhanced/dps_core), after the server has
  checked it and done it. A records screen, a log or a jail script can listen there, and this
  script never has to change for them. A player's game cannot fake a report.

  | Report | Sent when | Details |
  |---|---|---|
  | `police.fine` | A fine or a bill is paid | officer, citizen, amount, reason, notes |
  | `police.jail` | A player is jailed | officer, citizen, months |
  | `police.cash_seized` | An officer seizes cash | officer, citizen, amount |
  | `police.impound` | A vehicle is impounded | officer, plate, owned, seized, price, coords |

  Officer and citizen are citizen IDs. Nothing is stored by this script.
- **Fines work, and take one road (0.4.0).** Before, a fine was taken from the player and then
  paid to a banking script by name. On a server without that script the payment failed and the
  player was refunded, so no fine could ever be issued.
  - A fine, a bill and a speed camera fine now all pay into a department's account through
    [dps_core](https://github.com/DPS-Enhanced/dps_core). No banking script is named.
  - The money goes to **the officer's own department**: a sheriff's fine pays the sheriff's
    account. A speed camera pays `police`.
  - If the money cannot be banked, the player gets it back. A fine never just vanishes.
  - A bill now needs the officer on duty, and its amount is checked the same way as a fine's.
  - A speed camera fine must be one of the fines in the config.
- **The ankle tracker is made safe (0.3.1).**
  - Only an on-duty officer can fit or remove one. Before, any player standing close could.
  - The server reads where a tracked player is from its own copy of them. Before, the tracked
    player's own game reported the place and named who to tell, so it could send any position
    to any player.
  - Fitting or removing one is reported as `police.tracker`.
  - The last two calls to the old phone script are gone: the tracker alert, and a billing mail
    that nothing ever sent. This script no longer names any phone.

## Install

1. Put this folder in `resources/[dps]/`.
2. Do not run `qbx_policejob` as well. This resource answers to its name.
3. `ensure dps_police` after `qbx_core` and `ox_inventory`.

Needs `ox_lib`, `oxmysql`, `qbx_core` and `ox_inventory`. The cop car trunks need `ox_target`. A
job vehicle's keys are given through `qbx_vehiclekeys`.

It works with these other DPS resources:

| Resource | What it does for police |
|---|---|
| [dps_core](https://github.com/DPS-Enhanced/dps_core) | Calls to the dispatch board, the city account that fines are paid into, and reports |
| [dps_jail](https://github.com/DPS-Enhanced/dps_jail) | Holds a prisoner for the sentence. `/jail` hands them over with no other set-up. |
| [dps_lib](https://github.com/DPS-Enhanced/dps_lib) | The cuff and speed camera sounds |

These items must exist in ox_inventory: `handcuffs`, `empty_evidence_bag`, `filled_evidence_bag`,
`heavyarmor`, `police_stormram`, `moneybag` (seized cash) and `lockpick` (cop car trunks).

## Commands

| Command | What it does |
|---|---|
| `/cuff`, `/sc` | Cuff or soft cuff the nearest player |
| `/escort` | Escort the nearest player |
| `/jail`, `/unjail [id]` | Jail the nearest player (it asks for the months), or release a player |
| `/fine` | Fine a citizen within 5 metres |
| `/seizecash` | Seize the nearest player's cash |
| `/callsign [number]` | Set your callsign |
| `/spikestrip` | Place a spike strip |
| `/pobject [cone/barrier/roadsign/tent/light/delete]` | Place or remove a road object. Any name in `objects` in `config/shared.lua` works. |
| `/flagplate [plate] [reason]`, `/unflagplate [plate]`, `/plateinfo [plate]` | Flag, unflag or check a plate |
| `/depot [price]`, `/impound` | Depot a vehicle for a fee, or impound it for good |
| `/anklet`, `/ankletlocation [citizenId]` | Fit a tracker, or find one |
| `/takedna [id]` | Take a DNA sample |
| `/clearcasings`, `/clearblood` | Clear evidence nearby |
| `/cam [cam]` | View a security camera |
| `/grantlicense`, `/revokelicense` | Give or take a licence |
| `/paytow [id]`, `/paylawyer [id]` | Pay a tow driver or a lawyer |
| `/911p [message]` | Anyone: send a report to the police |

Keys, for an on-duty officer:

- **E**: remove the spike strip you stand at. A key binding.
- **G**: pick up the evidence in reach. Evidence is found by aiming the flashlight at it.
- **Backspace**: close a security camera.

For other scripts:

- `exports.dps_police:IsHandcuffed()` on the player's game: is this player cuffed.
- The event `police:server:policeAlert` (text, camera ID), sent from a player's game, raises a
  call where that player is.
- The event `police:server:panic`, sent from an on-duty officer's game, raises a 10-33 call.
  Nothing in this resource sends it.

## Change it

- `config/shared.lua`: stations, garages, armory, radar fines, the top fine allowed.
- `config/client.lua`: job vehicles, their liveries and extras, the security cameras, and the speed
  cameras. The speed cameras are off until `radars.enableRadars` is `true`.
- `config/server.lua`: which rank can give licences, tow and lawyer pay, what a cop car trunk holds.
