#define ST_STATION_RADAR_PASSIVE_RANGE 1400
#define ST_STATION_RADAR_ACTIVE_RANGE 2200
#define ST_STATION_RADAR_EMISSION_RANGE 2800

/// Map-placeable station radar with an ordinary computer frame and circuit board.
/obj/machinery/computer/stationtrauma_station_radar
	name = "консоль управления радаром"
	desc = "Показывает окрестности станции и позволяет запустить активное сканирование."
	icon_state = MAP_SWITCH("computer", "/obj/machinery/computer/shuttle")
	icon_screen = "shuttle"
	icon_keyboard = "tech_key"
	circuit = /obj/item/circuitboard/computer/stationtrauma_station_radar
	/// The station sensor cache this console supplies.
	var/datum/stationtrauma_overmap_sector/space/home/radar_network

/obj/machinery/computer/stationtrauma_station_radar/process()
	. = ..()
	var/datum/stationtrauma_overmap_sector/space/home/home = radar_sector()
	if(home != radar_network)
		radar_network?.station_radar_machines.Remove(src)
		radar_network = home
		if(home)
			home.station_radar_machines |= src
	home?.sample_station_radar()

/obj/machinery/computer/stationtrauma_station_radar/Destroy()
	radar_network?.station_radar_machines.Remove(src)
	radar_network = null
	return ..()

/obj/machinery/computer/stationtrauma_station_radar/proc/radar_hardware_online()
	return anchored && is_operational && !panel_open && is_station_level(z) && !istype(get_area(src), /area/shuttle)

/obj/item/circuitboard/computer/stationtrauma_station_radar
	name = "консоль управления радаром"
	greyscale_colors = CIRCUIT_COLOR_COMMAND
	build_path = /obj/machinery/computer/stationtrauma_station_radar

/// Resolve the station installation from the machine's actual location.
/obj/machinery/computer/stationtrauma_station_radar/proc/radar_sector()
	if(!radar_hardware_online())
		return null
	var/datum/stationtrauma_overmap_sector/space/home/sector = SSstationtrauma_space_voyage.sectors["epsilon_eridani"]
	return sector?.ready ? sector : null

/obj/machinery/computer/stationtrauma_station_radar/ui_interact(mob/user, datum/tgui/ui)
	. = ..()
	open_overmap_console(user, ui, "StationRadar")

/obj/machinery/computer/stationtrauma_station_radar/ui_status(mob/user, datum/ui_state/state)
	if(!radar_sector() || (!isobserver(user) && !can_interact(user)))
		return UI_CLOSE
	return overmap_console_status(user, ..())

/obj/machinery/computer/stationtrauma_station_radar/ui_data(mob/user)
	if(ui_status(user, ui_state(user)) < UI_UPDATE)
		return list()
	var/datum/stationtrauma_overmap_sector/space/home/sector = radar_sector()
	return sector?.station_radar_data() || list()

/obj/machinery/computer/stationtrauma_station_radar/ui_act(action, list/params, datum/tgui/ui, datum/ui_state/state)
	. = ..()
	if(.)
		return
	if(action != "scan" || ui_status(ui.user, state) != UI_INTERACTIVE)
		return FALSE
	var/datum/stationtrauma_overmap_sector/space/home/sector = radar_sector()
	if(!sector?.sample_station_radar(active = TRUE))
		return FALSE
	playsound(src, 'sound/machines/radar-ping.ogg', 50, FALSE)
	return TRUE

/// The sector owns one set of measurements for all connected consoles.
/datum/stationtrauma_overmap/station_sensor/New(datum/stationtrauma_overmap_sector/space/home/home)
	. = ..(process_movement = FALSE)
	sector = home
	sites = home.sites

/datum/stationtrauma_overmap/station_sensor/Destroy()
	sites = list()
	sector = null
	return ..()

/datum/stationtrauma_overmap/station_sensor/radar_online()
	var/datum/stationtrauma_overmap_sector/space/home/home = sector
	for(var/obj/machinery/computer/stationtrauma_station_radar/machine as anything in home?.station_radar_machines)
		if(!QDELETED(machine) && machine.radar_hardware_online())
			return TRUE
	return FALSE

/datum/stationtrauma_overmap/station_sensor/passive_radar_range()
	return ST_STATION_RADAR_PASSIVE_RANGE

/datum/stationtrauma_overmap/station_sensor/radar_emission_range()
	return ST_STATION_RADAR_EMISSION_RANGE

/// Sample the shared station cache. Hardware is validated at each machine's entry point.
/datum/stationtrauma_overmap_sector/space/home/proc/sample_station_radar(active = FALSE)
	var/datum/stationtrauma_overmap_site/space/docking_target/station = sites["traffic:station"]
	if(!ready || QDELETED(station))
		return FALSE
	if(!station_radar)
		station_radar = new(src)
	if(active && world.time < station_radar.next_scan)
		return FALSE
	if(!active && world.time < station_radar.next_listen)
		return TRUE
	if(active)
		station_radar.next_scan = world.time + station_radar.radar_cooldown
		station_radar.last_ping = world.time
	else
		station_radar.next_listen = world.time + ST_RADAR_REFRESH
	station_radar.pos_x = station.pos_x
	station_radar.pos_y = station.pos_y
	var/reach = active ? ST_STATION_RADAR_ACTIVE_RANGE : station_radar.passive_radar_range()
	station_radar.observe_ships(reach, passive = !active)
	station_radar.observe_radar_sites(reach)
	station_radar.prune_radar_contacts()
	station_radar.prune_radar_emissions()
	if(active)
		station_radar.emit_radar_pulse()
	return TRUE

/// Serialize the station's public chart and sampled contacts, never per-crew discoveries.
/datum/stationtrauma_overmap_sector/space/home/proc/station_radar_data()
	if(!station_radar && !sample_station_radar())
		return null
	var/datum/stationtrauma_overmap_site/space/docking_target/station = sites["traffic:station"]
	var/list/routes = list()
	for(var/site_id in sites)
		var/datum/stationtrauma_overmap_site/space/site = sites[site_id]
		if(!station_radar.knows_site(site) || site.host || site.failed || site.pad_parent || istype(site, /datum/stationtrauma_overmap_site/space/nukeops_berth) || istype(site, /datum/stationtrauma_overmap_site/space/distress/casualty))
			continue
		var/kind
		var/label
		if(istype(site, /datum/stationtrauma_overmap_site/space/docking_target))
			kind = "station"
			label = "Станция"
		else if(istype(site, /datum/stationtrauma_overmap_site/space/planet))
			kind = "planet"
			label = "Планета"
		else if(istype(site, /datum/stationtrauma_overmap_site/space/jump_point))
			kind = "jump"
			label = "Блюспейс-переход"
		else if(!site.discovered)
			kind = "signal"
			label = "Обнаруженный объект"
		else
			continue
		routes += list(list(
			"id" = site_id, "name" = site.discovered ? site.name : label, "kind" = kind, "type" = label,
			"x" = site.pos_x, "y" = site.pos_y, "failed" = FALSE,
			"distance" = round(station_radar.distance_to(site)),
		))
	var/scan_age = isnull(station_radar.last_ping) ? null : (world.time - station_radar.last_ping) / (1 SECONDS)
	var/scan_cooldown = max(0, (station_radar.next_scan - world.time) / (1 SECONDS))
	return list(
		"sector" = id, "sector_name" = name, "vessel_name" = station.name,
		"x" = station.pos_x, "y" = station.pos_y, "au_scale" = ST_SPACE_AU_SCALE,
		"star" = list("x" = 0, "y" = 0, "name" = star_name, "radius" = star_radius),
		"celestial_bodies" = celestial_bodies, "routes" = routes,
		"ship_contacts" = station_radar.ship_echo_data(),
		"sensor_range" = station_radar.passive_radar_range(), "scan_age" = scan_age,
		"radar" = list("online" = station_radar.radar_online(), "active_range" = ST_STATION_RADAR_ACTIVE_RANGE, "cooldown" = scan_cooldown),
		"emissions" = station_radar.radar_emission_data(),
		"scan_ready" = !scan_cooldown, "scan_cooldown" = scan_cooldown,
		"course" = 0, "dock_range" = 0, "interference" = 0,
		"preparing" = FALSE, "relocating" = FALSE,
		"path" = list(), "zones" = list(), "terrain" = list(), "trajectory" = list(),
	)

#undef ST_STATION_RADAR_PASSIVE_RANGE
#undef ST_STATION_RADAR_ACTIVE_RANGE
#undef ST_STATION_RADAR_EMISSION_RANGE
