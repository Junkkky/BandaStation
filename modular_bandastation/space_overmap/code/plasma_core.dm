#define ST_PLASMA_FLOW 2.6
#define ST_PLASMA_TEMPERATURE 600
#define ST_PLASMA_POWER (300 KILO WATTS)
/// One quarter of the intake powers the turbine, the rest feeds the nozzles.
#define ST_PLASMA_FUEL_RATE (ST_PLASMA_FLOW / 0.75)
/// Casing heat input after the block is comfortably above the minimum operating temperature.
#define ST_PLASMA_HOLD_POWER (8 KILO WATTS)
/// Extra casing heat at startup so a cold chamber cannot prevent ignition.
#define ST_PLASMA_WARMUP_POWER (14 KILO WATTS)
#define ST_PLASMA_BOOST_FLOW 1.5
#define ST_PLASMA_BOOST_THRUST 1.35

/** The plasma turbine uses the existing ship-core control and pipe contract. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/plasma
	name = "?????????? ???????"
	desc = "??????? ????? ?????? ??? ????????? ????????????? ? ?????? ?????????? ????????? ? ??????."
	connection_description = "??? ?????????????? ??????? ? ??????????? EAST ?????? ????????? ? ???????? ??????, ??????? ??? ?????? ????. ?????? ??? ??????? ????????? ????????? ???????."
	port_reach = 1
	dir = EAST
	icon = 'icons/obj/machines/engine/turbine.dmi'
	icon_state = "core_rotor"
	SET_BASE_VISUAL_PIXEL(0, 0)
	bound_x = -32
	bound_y = 0
	bound_width = 96
	bound_height = 32
	sleeve_origin = 0
	circuit = /obj/item/circuitboard/machine/stationtrauma_plasma_core
	injection_limit = ST_PLASMA_FUEL_RATE * ST_PLASMA_BOOST_FLOW
	integrity_failure = 0.5
	nominal_power = ST_PLASMA_POWER
	propellant_gas = /datum/gas/plasma
	propellant_temperature = ST_PLASMA_TEMPERATURE
	converter_flow = ST_PLASMA_FLOW / 3
	converter_supply = 3
	thermal_capacity = 3000
	passive_heat_loss = 0.05
	working_heat = 30
	warning_heat = 75
	trip_heat = 120
	damage_heat = 140
	meltdown_grace = 0
	soundloop_type = /datum/looping_sound/stationtrauma_fusion/plasma
	overdrive_sound_type = /datum/looping_sound/stationtrauma_fusion/overdrive/plasma
	/// A breached casing leaks actual pipeline gas until repaired by rebuilding or isolated by valves.
	var/leaking = FALSE
	/// Prevent recursive destruction while the catastrophic failure vents the remaining gas.
	var/rupturing = FALSE
	/// Keep the gas ports perpendicular to the long axis of the turbine casing.
	var/side_ports = TRUE

/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/plasma/set_init_directions()
	if(!side_ports)
		return ..()
	initialize_directions = turn(dir, 90) | turn(dir, -90)

/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/plasma/get_node_connects()
	if(!side_ports)
		return ..()
	return list(turn(dir, 90), turn(dir, -90))

/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/plasma/Initialize(mapload)
	setDir(dir)
	return ..()

/** Keep the three-tile casing centred while its real pipe ports rotate with the hull. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/plasma/setDir(newdir)
	. = ..()
	var/horizontal = dir & (EAST|WEST)
	bound_width = horizontal ? 96 : 32
	bound_height = horizontal ? 32 : 96
	bound_x = horizontal ? -32 : 0
	bound_y = horizontal ? 0 : -32

/** Native frames rebuild in the default direction; the open panel allows real pipe reconnection. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/plasma/wrench_act(mob/living/user, obj/item/tool)
	return default_change_direction_wrench(user, tool) ? ITEM_INTERACT_SUCCESS : ITEM_INTERACT_BLOCKING

/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/plasma/update_icon_nopipes()
	icon_state = "core_rotor"

/** Assemble the native turbine's three existing sprites without separate invisible machinery. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/plasma/update_overlays()
	. = ..()
	. += casing_overlays()

/** The compressor, outlet turbine and their indicators around the rotor. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/plasma/proc/casing_overlays()
	. = list()
	var/list/offset = dir2offset(dir)
	for(var/side in list(-1, 1))
		var/mutable_appearance/casing = mutable_appearance(icon, side < 0 ? "inlet_compressor" : "turbine_outlet")
		casing.dir = dir
		casing.pixel_x = side * offset[1] * ICON_SIZE_X
		casing.pixel_y = side * offset[2] * ICON_SIZE_Y
		. += casing
		var/mutable_appearance/indicator = mutable_appearance(icon, "[side < 0 ? "inlet" : "outlet"]_[output > 0 ? "on" : "off"]")
		indicator.dir = dir
		indicator.pixel_x = casing.pixel_x
		indicator.pixel_y = casing.pixel_y
		. += indicator
	if(output > 0)
		var/mutable_appearance/rotor = mutable_appearance(icon, "core_on")
		rotor.dir = dir
		. += rotor
	if(panel_open)
		var/mutable_appearance/panel = mutable_appearance(icon, "core_open")
		panel.dir = dir
		. += panel

/** The turbine keeps its own light and sound, but shares the native loop lifecycle. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/plasma/refresh_effects()
	var/next_state = "[output > 0]-[overdrive_active()]-[tripped]-[panel_open]"
	if(effects_state == next_state)
		return
	effects_state = next_state
	if(output > 0)
		soundloop?.start()
		set_light(3, 1, "#D3A1FF")
	else
		soundloop?.stop()
		set_light(0)
	if(overdrive_active())
		overdrive_sound?.start()
	else
		overdrive_sound?.stop()
	update_appearance()

/** The turbine burns plasma without producing fusion neutrons. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/plasma/radiation_range()
	return 0

/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/plasma/thrust_multiplier()
	return overdrive_active() ? ST_PLASMA_BOOST_THRUST : 1

/** Plasma casings that have already failed continue to leak when the installation is switched off. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/plasma/process(seconds_per_tick)
	. = ..()
	if(!QDELETED(src) && leaking && seconds_per_tick > 0)
		leak_gas(seconds_per_tick)

/// Casing heat from the real burn, with extra retention around ignition.
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/plasma/thermal_watts()
	var/warmup = clamp((working_heat + 25 - heat) / 25, 0, 1)
	var/holding = (ST_PLASMA_HOLD_POWER + ST_PLASMA_WARMUP_POWER * warmup) * min(1, output / (ST_CORE_IDLE_LEVEL / 100))
	return holding + 4500 * output + 19000 * max(0, output - 1)

/** A critically overheated plasma casing can vent its pipe gas. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/plasma/overheat_damage(seconds_per_tick)
	leaking = TRUE
	return ..()

/** Burn part of the intake for power, leaving the remainder hot for the nozzles. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/plasma/deliver(seconds_per_tick)
	if(!parents[1] || !nodes[1])
		return
	var/datum/gas_mixture/inlet = airs[1]
	var/datum/gas_mixture/outlet = airs[2]
	var/flow = min(injection_limit, ST_PLASMA_FUEL_RATE * target / 100 * (overdrive ? ST_PLASMA_BOOST_FLOW : 1))
	var/venting = parents[2] && nodes[2] && outlet.return_pressure() < ST_CORE_EXHAUST_PRESSURE
	var/burn_rate = flow * 0.25
	var/datum/gas_mixture/parcel = flow > 0 ? inlet.remove_specific(/datum/gas/plasma, (venting ? flow : burn_rate) * seconds_per_tick) : null
	if(!parcel)
		return
	fuel_flow = parcel.moles[/datum/gas/plasma] / seconds_per_tick
	output = fuel_flow / (venting ? ST_PLASMA_FUEL_RATE : ST_PLASMA_FUEL_RATE * 0.25)
	var/obj/structure/cable/cable = locate() in loc
	if(cable?.powernet)
		cable.powernet.newavail += power_to_energy(nominal_power * output)
	if(venting)
		parcel.adjust_gas(/datum/gas/plasma, -fuel_flow * 0.25 * seconds_per_tick)
		parcel.temperature = max(parcel.temperature, ST_PLASMA_TEMPERATURE)
		outlet.merge(parcel)
	qdel(parcel)
	update_parents()

/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/plasma/fuel_reserve()
	return stationtrauma_fuel_gauges(list(parents[1]), list(/datum/gas/plasma = "Плазма"))

/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/plasma/ui_data(mob/user)
	. = ..()
	.["fuel_label"] = "?????? ??????"
	.["exhaust_label"] = "?????????? ??????"
	.["max_level"] = 100
	.["power"] = round(nominal_power * output / (1 KILO WATTS), 0.1)
	.["injection_max"] = ST_PLASMA_FUEL_RATE * ST_PLASMA_BOOST_FLOW
	.["leaking"] = leaking

/** Keep the shared controls, with plasma-specific injector and manual limits. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/plasma/control(action, list/params, mob/user)
	if(action != "level" && action != "injection")
		return ..()
	if(panel_open || !IS_FINITE(params["value"]))
		return FALSE
	if(action == "level")
		level = clamp(round(params["value"]), 0, 100)
	else
		injection_limit = clamp(params["value"], 0, ST_PLASMA_FUEL_RATE * ST_PLASMA_BOOST_FLOW)
	return TRUE

/** A breached block spills its own gas into the actual compartment, where native plasma fire needs oxygen. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/plasma/proc/leak_gas(seconds_per_tick)
	var/turf/open/ground = get_turf(src)
	if(!istype(ground))
		return
	var/ignition_temperature = ground.return_air()?.temperature || TCMB
	for(var/datum/gas_mixture/stored as anything in airs)
		var/datum/gas_mixture/escaped = stored.remove(min(stored.total_moles(), seconds_per_tick))
		if(escaped)
			ignition_temperature = max(ignition_temperature, escaped.temperature)
			ground.assume_air(escaped)
	update_parents()
	ground.hotspot_expose(ignition_temperature, 125)
	ground.air_update_turf(FALSE, FALSE)

/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/plasma/atom_break(damage_flag)
	. = ..()
	leaking = TRUE

/** Heavy external destruction can rupture a hot block even with the thermal interlock enabled. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/plasma/atom_destruction(damage_flag)
	if(!rupturing && (output > 0 || heat > 0))
		meltdown()
		return
	return ..()

/** Catastrophic overheating or a destroyed hot casing vents its contents before the local blast. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/plasma/meltdown()
	if(rupturing)
		return
	rupturing = TRUE
	var/turf/ground = get_turf(src)
	message_admins("[src] ruptured at [ADMIN_VERBOSEJMP(ground)].")
	log_game("[src] ruptured at [AREACOORD(ground)].")
	leak_gas(INFINITY)
	qdel(src)
	explosion(ground, devastation_range = 1, heavy_impact_range = 3, light_impact_range = 5, flame_range = 4)

/** Rebuildable plasma turbine. */
/obj/item/circuitboard/machine/stationtrauma_plasma_core
	name = "плазменный тяговый блок"
	greyscale_colors = CIRCUIT_COLOR_ENGINEERING
	build_path = /obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/plasma
	req_components = list(/datum/stock_part/micro_laser = 2, /datum/stock_part/capacitor = 2, /obj/item/stack/sheet/plasteel = 3)

/** Existing ship engineering research prints both new installation boards. */
/datum/design/board/stationtrauma_plasma_core
	parent_type = /datum/design/board/stationtrauma_engine
	name = "Плата плазменного тягового блока"
	build_path = /obj/item/circuitboard/machine/stationtrauma_plasma_core

/** Converter board for the central plasma block. */
/** Electrical compressor recordings already supplied by the build. */
/datum/looping_sound/stationtrauma_fusion/plasma
	start_sound = 'sound/machines/generator/generator_start.ogg'
	start_length = 0.4 SECONDS
	mid_sounds = list('sound/machines/generator/generator_mid1.ogg')
	mid_length = 0.4 SECONDS
	end_sound = 'sound/machines/generator/generator_end.ogg'
	volume = 25

/** A stressed compressor layer during helm afterburner. */
/datum/looping_sound/stationtrauma_fusion/overdrive/plasma
	mid_sounds = list('sound/machines/generator/generator_mid3.ogg')
	mid_length = 0.4 SECONDS

#undef ST_PLASMA_FLOW
#undef ST_PLASMA_TEMPERATURE
#undef ST_PLASMA_POWER
#undef ST_PLASMA_FUEL_RATE
#undef ST_PLASMA_HOLD_POWER
#undef ST_PLASMA_WARMUP_POWER
#undef ST_PLASMA_BOOST_FLOW
#undef ST_PLASMA_BOOST_THRUST
