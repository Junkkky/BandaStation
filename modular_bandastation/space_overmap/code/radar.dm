#define ST_RADAR_ACTIVE_MULTIPLIER 1.5
#define ST_RADAR_EMISSION_MEMORY (12 SECONDS)
#define ST_RADAR_EMISSION_CELL 120
#define ST_RADAR_SHIP_EMISSION_RANGE 1200

/datum/stationtrauma_overmap
	/// Earliest time another manual pulse can be sent.
	var/next_scan = 0
	/// Minimum period between pulses.
	var/radar_cooldown = 20 SECONDS

/datum/stationtrauma_overmap/proc/radar_emission_range()
	return ST_RADAR_SHIP_EMISSION_RANGE

/datum/stationtrauma_overmap/proc/emit_radar_pulse()
	var/datum/stationtrauma_overmap_sector/space/current_sector = sector
	if(!istype(current_sector) || !radar_visibility())
		return
	for(var/id in current_sector.ships)
		var/datum/stationtrauma_overmap/receiver = current_sector.ships[id]
		receiver.receive_radar_pulse(src)
	var/datum/stationtrauma_overmap_sector/space/home/home = current_sector
	if(istype(home))
		home.station_radar?.receive_radar_pulse(src)

/datum/stationtrauma_overmap/proc/receive_radar_pulse(datum/stationtrauma_overmap/source)
	if(source == src || !radar_online())
		return
	var/reach = radar_emission_range()
	if((pos_x - source.pos_x) ** 2 + (pos_y - source.pos_y) ** 2 > reach ** 2)
		return
	// Send the centre of the coarse cell, with no emitter key or live position.
	var/x = floor(source.pos_x / ST_RADAR_EMISSION_CELL) * ST_RADAR_EMISSION_CELL + ST_RADAR_EMISSION_CELL / 2
	var/y = floor(source.pos_y / ST_RADAR_EMISSION_CELL) * ST_RADAR_EMISSION_CELL + ST_RADAR_EMISSION_CELL / 2
	radar_emissions["[x]:[y]"] = list("x" = x, "y" = y, "radius" = ST_RADAR_EMISSION_CELL, "expires" = world.time + ST_RADAR_EMISSION_MEMORY)

/datum/stationtrauma_overmap/proc/prune_radar_emissions()
	for(var/id in radar_emissions)
		if(radar_emissions[id]["expires"] <= world.time)
			radar_emissions -= id

/datum/stationtrauma_overmap/proc/radar_emission_data()
	var/list/visible = list()
	for(var/id in radar_emissions)
		var/list/echo = radar_emissions[id]
		if(echo["expires"] > world.time)
			visible += list(list("x" = echo["x"], "y" = echo["y"], "radius" = echo["radius"]))
	return visible

/datum/stationtrauma_overmap/space
	/// One combat track shared by the helm and all fire control consoles.
	var/radar_lock_id
	/// Retained indication until a replacement target is acquired or the crew acknowledges it.
	var/radar_target_lost = FALSE

/datum/stationtrauma_overmap/space/passive_radar_range()
	return sensor_range

/datum/stationtrauma_overmap/space/proc/active_radar_range()
	return passive_radar_range() * ST_RADAR_ACTIVE_MULTIPLIER

/datum/stationtrauma_overmap/space/radar_online()
	if(!is_operational() || jump_target || !vessel.has_power())
		return FALSE
	for(var/obj/machinery/computer/stationtrauma_space_navigation/device as anything in vessel.radar_consoles)
		if(!QDELETED(device) && device.anchored && !device.panel_open && device.is_operational && vessel.shuttle_areas[get_area(device)])
			return TRUE
	return FALSE

/datum/stationtrauma_overmap/space/proc/radar_data()
	return list(
		"online" = radar_online(),
		"active_range" = active_radar_range(),
		"cooldown" = max(0, (next_scan - world.time) / (1 SECONDS)),
		"stealth" = stealth_equipment()?.radar_status(),
	)

/datum/stationtrauma_overmap/space/proc/lock_radar_contact(number)
	if(!isnum(number))
		return FALSE
	for(var/id in ship_observations)
		if(ship_observations[id]["id"] != number)
			continue
		var/list/record = radar_track(id)
		if(!record)
			return FALSE
		var/list/own_identity = transponder_identity()
		var/list/identity = record["identity"]
		if(own_identity && identity && own_identity["faction"] == identity["faction"])
			return FALSE
		radar_lock_id = id
		radar_target_lost = FALSE
		return TRUE
	return FALSE

/datum/stationtrauma_overmap/space/proc/clear_radar_lock(lost = FALSE)
	var/had_lock = !!radar_lock_id || radar_target_lost
	radar_target_lost = lost && !!radar_lock_id
	radar_lock_id = null
	return had_lock

/datum/stationtrauma_overmap/space/proc/update_radar_lock()
	if(radar_lock_id && !radar_track(radar_lock_id))
		clear_radar_lock(lost = TRUE)

/datum/stationtrauma_overmap/space/proc/radar_lock_data()
	if(!radar_lock_id)
		return null
	var/list/record = radar_track(radar_lock_id)
	if(!record)
		return null
	return list(
		"id" = record["id"], "x" = record["x"], "y" = record["y"],
		"vx" = record["vx"], "vy" = record["vy"],
		"identity" = record["identity"],
		"mode" = record["mode"], "trackable" = TRUE,
		"age" = (world.time - record["seen"]) / (1 SECONDS),
	)

/datum/stationtrauma_overmap/space/proc/reset_radar_sector()
	clear_radar_lock(lost = TRUE)
	radar_emissions.Cut()
