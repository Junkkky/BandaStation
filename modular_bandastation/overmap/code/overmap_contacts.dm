/** Persistent virtual destination and its physical berth. */
/datum/stationtrauma_overmap_site
	/// Stable mapped docking ID, independent of display name and storage z.
	var/id
	/// Crew-facing name of the destination or sensed source.
	var/name
	/// Virtual easting; physical turf coordinates are independent.
	var/pos_x
	/// Virtual northing; physical turf coordinates are independent.
	var/pos_y
	/// Unknown sites cannot be selected or disclosed by a navigation display until detected.
	var/discovered = TRUE
	/// Set only after the physical arrival guard succeeds, retained for subsequent visits.
	var/visited = FALSE
	/// Radius at which a fully prepared location may be entered.
	var/radius = 80
	/// Physical arrival point; null until the environment adapter finishes loading.
	var/obj/docking_port/stationary/berth
	/// Failed partial native loads must not allocate another copy on a repeated click.
	var/failed = FALSE

/datum/stationtrauma_overmap_site/Destroy()
	berth = null
	return ..()

/** Terrain is a line segment; collision, the sensor chart and hull impacts share exactly these coordinates. */
/datum/stationtrauma_overmap_terrain
	/// Crew-facing name of the obstacle.
	var/name = "скальный массив"
	/// Easting of the first line segment endpoint.
	var/pos_x = 0
	/// Northing of the first line segment endpoint.
	var/pos_y = 0
	/// Easting of the blocking line segment endpoint.
	var/end_x
	/// Northing of the blocking line segment endpoint.
	var/end_y
	/// Destroyed physical obstacles remain chart records, but no longer block movement or planning.
	var/blocking = TRUE

/datum/stationtrauma_overmap_terrain/New(ax, ay, bx, by)
	pos_x = ax
	pos_y = ay
	end_x = bx
	end_y = by

/** Nearest point gives both sensor range and the actual side of a hull impact. */
/datum/stationtrauma_overmap_terrain/proc/nearest(px, py)
	var/length_squared = (end_x - pos_x) ** 2 + (end_y - pos_y) ** 2
	var/fraction = length_squared ? clamp(((px - pos_x) * (end_x - pos_x) + (py - pos_y) * (end_y - pos_y)) / length_squared, 0, 1) : 0
	return list(pos_x + fraction * (end_x - pos_x), pos_y + fraction * (end_y - pos_y))

/** Serialize only discovered destinations; hidden names, IDs and coordinates stay server-side. */
/datum/stationtrauma_overmap/proc/known_sites()
	var/list/known = list()
	for(var/id in sites)
		var/datum/stationtrauma_overmap_site/site = sites[id]
		if(!knows_site(site))
			continue
		known += list(list("id" = id, "name" = site.name, "x" = site.pos_x, "y" = site.pos_y, "distance" = round(distance_to(site)), "failed" = site.failed, "visited" = (site.visited || visited_sites[site.id])))
	return known

/** Return this vessel identification reply; environment adapters supply the transmitter. */
/datum/stationtrauma_overmap/proc/transponder_identity()
	return null

/** An overmap object normally leaves the chart while its destination is prepared. */
/datum/stationtrauma_overmap/proc/sensor_observable()
	return !preparing

/** Sensor returns do not identify a target until a transponder answers. */
/datum/stationtrauma_overmap/proc/radar_visibility()
	return 1

/** A powered observer can use its most recent passive or active fix. */
/datum/stationtrauma_overmap/proc/radar_online()
	return is_operational()

/** Compare a position against this receiver's range and the target's masking. */
/datum/stationtrauma_overmap/proc/radar_sees(datum/stationtrauma_overmap/target, reach, passive)
	if(QDELETED(target) || target == src || target.sector != sector || !target.is_operational() || !target.sensor_observable())
		return FALSE
	var/visibility = target.radar_visibility()
	if(!passive && visibility < 1)
		return FALSE
	reach *= visibility
	return reach > 0 && (target.pos_x - pos_x) ** 2 + (target.pos_y - pos_y) ** 2 <= reach ** 2

/** Measurements retain sampled motion and copied registration, never live target references. */
/datum/stationtrauma_overmap/proc/observe_ships(reach, passive = FALSE)
	if(!sector)
		return 0
	var/found = 0
	for(var/id in sector.ships)
		var/datum/stationtrauma_overmap/other = sector.ships[id]
		if(radar_sees(other, reach, passive))
			found += record_ship_observation(id, other, passive ? "passive" : "active")
	return found

/** Last unexpired sensor fix. A radio packet alone cannot acquire or maintain a track. */
/datum/stationtrauma_overmap/proc/ship_sensor_observation(id)
	var/list/record = ship_observations[id]
	if(record && record["mode"] != "active" && record["mode"] != "passive")
		record = record["sensor_sample"]
	if(!record || !sector?.ships[id] || world.time - record["seen"] >= ST_NAV_SHIP_MEMORY)
		return null
	return record

/** Record a sensor or radio observation under its crew-local contact number. */
/datum/stationtrauma_overmap/proc/record_ship_observation(id, datum/stationtrauma_overmap/other, mode)
	if(QDELETED(other) || !sector || other == src || sector.ships[id] != other || !other.radar_visibility())
		return 0
	var/list/identity = other.radar_visibility() == 1 ? other.transponder_identity() : null
	return record_contact_observation(id, other.pos_x, other.pos_y, mode, identity)

/** Store a sampled position under the crew's contact number, independent of what produced the echo. */
/datum/stationtrauma_overmap/proc/record_contact_observation(id, sample_x, sample_y, mode, list/identity, list/fauna)
	var/list/previous = ship_observations[id]
	if(previous && world.time - previous["seen"] >= ST_NAV_SHIP_MEMORY)
		previous = null
	var/number
	if(previous)
		number = previous["id"]
	else
		next_contact_number++
		number = next_contact_number
	var/list/observation = list("id" = number, "x" = sample_x, "y" = sample_y, "seen" = world.time, "mode" = mode)
	if(previous)
		if(mode != "active" && mode != "passive")
			if(previous["mode"] == "active" || previous["mode"] == "passive")
				observation["sensor_sample"] = previous
			else if(previous["sensor_sample"])
				observation["sensor_sample"] = previous["sensor_sample"]
		var/seconds = (world.time - previous["seen"]) / (1 SECONDS)
		if(seconds > 0)
			observation["vx"] = (sample_x - previous["x"]) / seconds
			observation["vy"] = (sample_y - previous["y"]) / seconds
		else if(!isnull(previous["vx"]))
			// Active, passive and radio samples may arrive in the same tick.
			observation["vx"] = previous["vx"]
			observation["vy"] = previous["vy"]
	if(fauna)
		observation["fauna"] = fauna
	if(identity)
		observation["identity"] = identity.Copy()
	ship_observations[id] = observation
	return !previous

/** Find the recorded fix that is still valid for a combat track. */
/datum/stationtrauma_overmap/proc/radar_track(id, online = radar_online())
	var/list/sample = ship_sensor_observation(id)
	var/datum/stationtrauma_overmap/target = sector?.ships[id]
	if(!sample || QDELETED(target) || !online || !target.is_operational() || !target.sensor_observable())
		return null
	var/age = world.time - sample["seen"]
	if(radar_sees(target, passive_radar_range(), TRUE) && age <= ST_RADAR_REFRESH * 2)
		return sample
	if(sample["mode"] == "active" && age <= ST_RADAR_ACTIVE_FIX && target.radar_visibility() == 1)
		return sample
	return null

/** Drop expired measurements during sensor processing, even with every console closed. */
/datum/stationtrauma_overmap/proc/prune_radar_contacts()
	for(var/index = length(ship_observations), index >= 1, index--)
		var/id = ship_observations[index]
		var/list/record = ship_observations[id]
		var/datum/stationtrauma_overmap/target = sector?.ships[id]
		if(world.time - record["seen"] >= ST_NAV_SHIP_MEMORY || (!record["fauna"] && (QDELETED(target) || !target.radar_visibility())))
			ship_observations -= id

/** Publish copies of recorded data and current tracking eligibility. */
/datum/stationtrauma_overmap/proc/ship_echo_data()
	var/list/observations = list()
	var/online = radar_online()
	for(var/index = length(ship_observations), index >= 1, index--)
		var/id = ship_observations[index]
		var/list/record = ship_observations[id]
		var/age = world.time - record["seen"]
		var/datum/stationtrauma_overmap/target = sector?.ships[id]
		if(age >= ST_NAV_SHIP_MEMORY || (!record["fauna"] && (QDELETED(target) || !target.radar_visibility())))
			continue
		var/list/echo = list("id" = record["id"], "x" = record["x"], "y" = record["y"], "age" = age / (1 SECONDS), "mode" = record["mode"], "trackable" = !!radar_track(id, online))
		if(!isnull(record["vx"]))
			echo["vx"] = record["vx"]
			echo["vy"] = record["vy"]
		if(record["fauna"])
			echo["fauna"] = record["fauna"]
		var/list/identity = record["identity"]
		if(identity)
			echo["identity"] = identity.Copy()
		observations += list(echo)
	return observations
