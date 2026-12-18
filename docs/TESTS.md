# In-game test lists

Each new feature gets a quick way to try it in **ViceJobs > Diagnostics**, so nothing needs dozens of jobs to show up.

## Fire rescue (0.8.0-fire.15 and later)

1. Fire rescue page: **Spawn fire truck**: the saved look is on it, two firefighters sit inside.
2. Honk in the fire truck: "DISPATCH → FIRE RESCUE" with the call and a route.
3. Diagnostics > Fire rescue tests **Next fire call: car fire**: a burning car at the scene; the water cannon puts it out; "Fires left" goes
   down to 0, then "FIRE OUT" and a route back to the station.
4. **house fire**: three fires by the road, within the cannon's reach.
5. **dumpster fire**: one fire.
6. **person trapped**: an injured person by the fire; walking up on foot gives "RESCUED", and a bonus at the end.
7. **gang ambush**: no fire, the gang attacks; after the fight (or driving off) the call goes on back to the station.
8. Back at the station: stopping in front of it pays, and the call is in Recent jobs.
9. **Fire dispatcher: call me now**: answering routes to the station, where a truck and its crew wait; at the wheel
   the call starts. Declining (or no answer) drops it.
10. Dispatcher calls **often** (about 5 minutes): the phone rings by itself, never during a job.
11. The police ignore you in a fire truck.
12. Taxi, ambulance and tow truck still work.

## Trailer catalog (0.8.0-fire.16 and later)

1. Find a truck with a trailer the game made, take it, and sit at the wheel with the trailer hooked.
2. Diagnostics > Truck and trailer tests **Trailer catalog: type**: pick the type (Container, Flatbed, Dry van, Reefer, Tanker, Car carrier,
   Lowboy, Logging, Other).
3. **Trailer catalog: save the trailer behind**: type a note (colour, cargo), OK. The chat shows "Saved #N" with the
   trailer's model and how many parts it has.
4. Do it for every kind of trailer you find; `trailer_catalog.txt` (in the mod's folder) collects them.
