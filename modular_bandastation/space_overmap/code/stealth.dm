/obj/item/circuitboard/computer/stationtrauma_stealth
	name = "установка радиолокационной маскировки"
	build_path = /obj/machinery/computer/stationtrauma_stealth

/obj/item/circuitboard/computer/stationtrauma_stealth/syndicate
	name = "установка маскировки Синдиката"
	build_path = /obj/machinery/computer/stationtrauma_stealth/syndicate

/datum/uplink_item/stealthy_tools/ship_cloak
	name = "Плата корабельной маскировки Синдиката"
	desc = "Плата установки радиолокационной маскировки для корабля с навигационной консолью."
	item = /obj/item/circuitboard/computer/stationtrauma_stealth/syndicate
	cost = 8
	purchasable_from = UPLINK_NUKE_OPS

/datum/design/board/shuttle/stationtrauma_stealth
	name = "Плата установки маскировки"
	desc = "Управляет радиолокационной маскировкой корпуса корабля."
	build_path = /obj/item/circuitboard/computer/stationtrauma_stealth

/obj/machinery/computer/stationtrauma_stealth
	name = "установка радиолокационной маскировки"
	desc = "Ослабляет отражённый радиолокационный сигнал корпуса. Управляется с навигационной консоли."
	icon_screen = "shuttle"
	icon_keyboard = "tech_key"
	circuit = /obj/item/circuitboard/computer/stationtrauma_stealth
	active_power_usage = 20 KILO WATTS
	/// Fraction of the receiver's normal passive range.
	var/passive_visibility = 0.2
	/// Maximum duration of a continuous activation; zero is unlimited.
	var/cloak_duration = 90 SECONDS
	/// Time from deactivation to readiness.
	var/cloak_cooldown = 180 SECONDS
	/// Whether firing and power loss are ignored.
	var/admin_cloak = FALSE
	/// Hull whose radar cross-section this device controls.
	var/datum/weakref/vessel_ref
	/// Whether masking was activated and has not been disabled.
	var/cloaked = FALSE
	/// Timer for the end of each finite activation.
	var/cloak_timer
	/// End of the current activation or cooldown.
	var/cloak_until = 0
	var/ready_at = 0

/obj/machinery/computer/stationtrauma_stealth/syndicate
	name = "установка маскировки Синдиката"
	circuit = /obj/item/circuitboard/computer/stationtrauma_stealth/syndicate
	active_power_usage = 12 KILO WATTS
	passive_visibility = 0.05
	cloak_duration = 180 SECONDS
	cloak_cooldown = 120 SECONDS

/obj/machinery/computer/stationtrauma_stealth/admin
	name = "экспериментальная установка абсолютной маскировки"
	circuit = null
	use_power = NO_POWER_USE
	passive_visibility = 0
	cloak_duration = 0
	cloak_cooldown = 0
	admin_cloak = TRUE

/obj/machinery/computer/stationtrauma_stealth/post_machine_initialize()
	. = ..()
	connect_to_shuttle(FALSE, SSshuttle.get_containing_shuttle(src))

/obj/machinery/computer/stationtrauma_stealth/connect_to_shuttle(mapload, obj/docking_port/mobile/port, obj/docking_port/stationary/dock)
	. = ..()
	var/obj/docking_port/mobile/stationtrauma_space/old_hull = vessel_ref?.resolve()
	var/obj/docking_port/mobile/stationtrauma_space/hull = port
	if(!istype(hull) || !hull.shuttle_areas[get_area(src)])
		hull = null
	if(old_hull == hull)
		return
	disable_cloak()
	old_hull?.stealth_devices.Remove(src)
	vessel_ref = hull ? WEAKREF(hull) : null
	if(hull)
		hull.stealth_devices |= src

/obj/machinery/computer/stationtrauma_stealth/Destroy()
	disable_cloak()
	var/obj/docking_port/mobile/stationtrauma_space/hull = vessel_ref?.resolve()
	hull?.stealth_devices.Remove(src)
	vessel_ref = null
	return ..()

/obj/machinery/computer/stationtrauma_stealth/on_set_machine_stat(old_value)
	. = ..()
	if((machine_stat & (BROKEN | MAINT)) || (!admin_cloak && (machine_stat & NOPOWER)))
		disable_cloak()

/obj/machinery/computer/stationtrauma_stealth/process(seconds_per_tick)
	if(cloaked && hardware_status() != "ready")
		disable_cloak()

/obj/machinery/computer/stationtrauma_stealth/proc/hardware_status()
	var/obj/docking_port/mobile/stationtrauma_space/hull = vessel_ref?.resolve()
	if(QDELETED(hull) || !anchored || panel_open || !hull.shuttle_areas[get_area(src)] || (machine_stat & (BROKEN | MAINT)))
		return "broken"
	if(!admin_cloak && ((machine_stat & NOPOWER) || !hull.has_power()))
		return "unpowered"
	return "ready"

/obj/machinery/computer/stationtrauma_stealth/proc/radar_status()
	var/status = hardware_status()
	if(status == "ready")
		if(cloaked)
			status = "active"
		else if(world.time < ready_at)
			status = "cooldown"
	return list(
		"status" = status,
		"remaining" = cloak_duration ? max(0, (cloak_until - world.time) / (1 SECONDS)) : null,
		"cooldown" = max(0, (ready_at - world.time) / (1 SECONDS)),
		"admin" = admin_cloak,
	)

/obj/machinery/computer/stationtrauma_stealth/proc/enable_cloak()
	if(cloaked || world.time < ready_at || hardware_status() != "ready")
		return FALSE
	cloaked = TRUE
	if(!admin_cloak)
		update_use_power(ACTIVE_POWER_USE)
	if(cloak_duration)
		cloak_until = world.time + cloak_duration
		cloak_timer = addtimer(CALLBACK(src, PROC_REF(disable_cloak)), cloak_duration, TIMER_STOPPABLE)
	var/obj/docking_port/mobile/stationtrauma_space/hull = vessel_ref?.resolve()
	hull?.overmap?.radar_stealth_changed()
	return TRUE

/obj/machinery/computer/stationtrauma_stealth/proc/disable_cloak()
	if(!cloaked)
		return FALSE
	cloaked = FALSE
	deltimer(cloak_timer)
	cloak_timer = null
	cloak_until = 0
	ready_at = world.time + cloak_cooldown
	if(!admin_cloak)
		update_use_power(IDLE_POWER_USE)
	var/obj/docking_port/mobile/stationtrauma_space/hull = vessel_ref?.resolve()
	hull?.overmap?.radar_stealth_changed()
	return TRUE

/datum/stationtrauma_overmap/space/proc/stealth_equipment()
	RETURN_TYPE(/obj/machinery/computer/stationtrauma_stealth)
	var/obj/machinery/computer/stationtrauma_stealth/fallback
	for(var/obj/machinery/computer/stationtrauma_stealth/device as anything in vessel.stealth_devices)
		if(device.cloaked)
			return device
		if(!fallback || fallback.hardware_status() != "ready")
			fallback = device
	return fallback

/datum/stationtrauma_overmap/space/radar_visibility()
	for(var/obj/machinery/computer/stationtrauma_stealth/device as anything in vessel.stealth_devices)
		if(device.cloaked && device.hardware_status() == "ready")
			return device.passive_visibility
	return 1

/datum/stationtrauma_overmap/space/proc/toggle_stealth()
	var/obj/machinery/computer/stationtrauma_stealth/device = stealth_equipment()
	return device?.cloaked ? device.disable_cloak() : device?.enable_cloak()

/datum/stationtrauma_overmap/space/proc/reveal_weapon_discharge()
	for(var/obj/machinery/computer/stationtrauma_stealth/device as anything in vessel.stealth_devices)
		if(!device.admin_cloak)
			device.disable_cloak()

/datum/stationtrauma_overmap/space/proc/radar_stealth_changed()
	for(var/id in sector?.ships)
		var/datum/stationtrauma_overmap/space/observer = sector.ships[id]
		if(istype(observer) && observer.radar_lock_id == vessel.shuttle_id)
			observer.update_radar_lock()
