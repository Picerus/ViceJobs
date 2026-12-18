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

## Vehicle and trailer catalog (0.8.0-fire.19 and later)

Diagnostics > Truck and trailer tests has four tabs: Semi-trailers, Box trucks, Gooseneck trailers, Car trailers.
The new plugin is needed (restart the game once): it asks the game for the trailer hooked to your vehicle.

1. Semi-trailers: at the wheel of a truck with its trailer hooked, pick the Kind, **Save the trailer behind**, type a
   note (colour, cargo). The chat shows "Saved #N" with the trailer's model and its number of parts.
2. Box trucks: at the wheel of the truck itself, pick the Kind, **Save the truck I sit in**.
3. Gooseneck trailers: at the wheel of the big pickup with its gooseneck hooked, as in 1.
4. Car trailers: at the wheel of the car with its trailer hooked, as in 1.
5. Everything goes to `trailer_catalog.txt` in the mod's folder.
