/// One shared sensor/effect snapshot per hull and TGUI cycle, instead of one build per console.
#define ST_CONSOLE_SNAPSHOT_WAIT 9

SUBSYSTEM_DEF(stationtrauma_console_data)
	name = "StationTrauma console data"
	wait = ST_CONSOLE_SNAPSHOT_WAIT
	ss_flags = SS_NO_INIT
	priority = FIRE_PRIORITY_TGUI
	runlevels = RUNLEVEL_LOBBY | RUNLEVELS_DEFAULT

	/// Hull snapshots keyed by the map whose consoles read them.
	var/list/snapshots = list()
	/// Game tick of the last snapshot build.
	var/list/snapshot_times = list()

/datum/controller/subsystem/stationtrauma_console_data/fire(resumed = FALSE)
	if(resumed)
		return
	for(var/sector_id in SSstationtrauma_space_voyage.sectors)
		var/datum/stationtrauma_overmap_sector/space/sector = SSstationtrauma_space_voyage.sectors[sector_id]
		for(var/ship_id in sector.ships)
			var/datum/stationtrauma_overmap/space/map = sector.ships[ship_id]
			if(!should_sample(map))
				snapshots -= map
				snapshot_times -= map
				continue
			snapshots[map] = map.build_console_snapshot()
			snapshot_times[map] = world.time

/// Only hulls with a console window open pay for the shared build.
/datum/controller/subsystem/stationtrauma_console_data/proc/should_sample(datum/stationtrauma_overmap/space/map)
	if(QDELETED(map) || !map.vessel)
		return FALSE
	for(var/obj/machinery/console as anything in map.vessel.overmap_consoles)
		if(!QDELETED(console) && length(console.open_uis))
			return TRUE
	return FALSE

/// A snapshot older than two cycles is stale; the console builds its own data instead.
/datum/controller/subsystem/stationtrauma_console_data/proc/snapshot_for(datum/stationtrauma_overmap/space/map)
	var/list/snapshot = snapshots[map]
	if(!snapshot || world.time - snapshot_times[map] > wait * 2)
		return null
	return snapshot

/// A shot, scan or new contact must show immediately instead of waiting for the next cycle.
/datum/controller/subsystem/stationtrauma_console_data/proc/invalidate(datum/stationtrauma_overmap/map)
	snapshots -= map
	snapshot_times -= map

#undef ST_CONSOLE_SNAPSHOT_WAIT
