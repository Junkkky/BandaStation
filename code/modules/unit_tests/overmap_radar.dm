/// A configurable return lets the sensor test exercise its boundaries without advancing a hull.
/datum/stationtrauma_overmap/space/radar_test_target
	var/test_visibility = 1

/datum/stationtrauma_overmap/space/radar_test_target/New()
	return

/datum/stationtrauma_overmap/space/radar_test_target/is_operational()
	return TRUE

/datum/stationtrauma_overmap/space/radar_test_target/radar_online()
	return FALSE

/datum/stationtrauma_overmap/space/radar_test_target/update_parallax()
	return

/datum/stationtrauma_overmap/space/radar_test_target/radar_visibility()
	return test_visibility

/datum/stationtrauma_overmap/space/radar_test_target/transponder_identity()
	return list("callsign" = "Test carrier", "faction" = "Test registry")

/datum/unit_test/overmap_standard_dock/radar/Run()
	var/datum/stationtrauma_overmap_sector/space/home/test_sector = allocate(/datum/stationtrauma_overmap_sector/space/home)
	navigation.sites = list()
	TEST_ASSERT(test_sector.register("observer", navigation), "Observer must join the sector")
	var/obj/machinery/computer/stationtrauma_space_navigation/console = allocate(/obj/machinery/computer/stationtrauma_space_navigation, get_turf(ship))
	console.connect_to_shuttle(FALSE, ship)
	TEST_ASSERT(navigation.radar_online(), "The real navigation console should provide radar")

	var/datum/stationtrauma_overmap/space/radar_test_target/target = allocate(/datum/stationtrauma_overmap/space/radar_test_target)
	TEST_ASSERT(test_sector.register("private-shuttle-key", target), "Target must join the sector")
	var/reach = navigation.passive_radar_range()
	target.pos_x = navigation.pos_x + reach / 2
	target.pos_y = navigation.pos_y
	navigation.listen()
	var/list/contact = navigation.ship_observations["private-shuttle-key"]
	TEST_ASSERT(contact, "A normal target must be passively tracked")
	TEST_ASSERT_EQUAL(contact["identity"]["callsign"], "Test carrier", "The transponder must identify a passively discovered vessel")
	TEST_ASSERT(navigation.lock_radar_contact(contact["id"]), "The crew's numbered fix should be lockable")
	TEST_ASSERT(!navigation.lock_radar_contact("private-shuttle-key"), "A forged real shuttle ID cannot be used to lock")

	target.test_visibility = 0.2
	navigation.listen()
	TEST_ASSERT(!navigation.radar_lock_id && navigation.radar_target_lost, "Ordinary masking must cut the lock outside passive range")
	TEST_ASSERT(!navigation.radar_sees(target, reach * 2, FALSE), "The active pulse must not defeat masking")
	target.pos_x = navigation.pos_x + reach * 0.1
	navigation.listen()
	var/list/close_fix = navigation.ship_observations["private-shuttle-key"]
	TEST_ASSERT(!close_fix["identity"], "A close passive detection of a masked ship must remain unidentified")
	TEST_ASSERT(navigation.lock_radar_contact(close_fix["id"]), "The contact can be locked within the reduced passive range")
	target.test_visibility = 0.05
	navigation.listen()
	TEST_ASSERT(!navigation.radar_lock_id, "Syndicate masking must have a shorter passive range")

	target.test_visibility = 0
	navigation.listen()
	TEST_ASSERT(!length(navigation.ship_echo_data()), "Admin masking cannot yield a current or historic radar marker")
	target.emit_radar_pulse()
	TEST_ASSERT(!length(navigation.radar_emission_data()), "Admin masking must suppress emitted contacts")
	target.test_visibility = 0.2
	target.emit_radar_pulse()
	var/list/emissions = navigation.radar_emission_data()
	TEST_ASSERT_EQUAL(length(emissions), 1, "An ordinary masked emitter must still produce an anonymous pulse")
	var/list/emission = emissions[1]
	TEST_ASSERT(!emission["id"] && !emission["identity"] && emission["radius"] > 0, "Emission must only describe a coarse area")

	target.test_visibility = 1
	target.pos_x = navigation.pos_x + reach * 1.25
	navigation.observe_ships(navigation.active_radar_range())
	var/list/active_fix = navigation.ship_observations["private-shuttle-key"]
	var/sample_x = active_fix["x"]
	target.pos_x += reach
	var/list/echoes = navigation.ship_echo_data()
	var/list/echo = echoes[1]
	TEST_ASSERT_EQUAL(echo["x"], sample_x, "A moving target must not update an active-only snapshot")
	active_fix["seen"] = world.time - 40 SECONDS
	TEST_ASSERT(!navigation.lock_radar_contact(active_fix["id"]), "Expired active snapshots cannot acquire locks")
	navigation.reset_radar_sector()
	TEST_ASSERT(!length(navigation.radar_emission_data()), "A sector transfer must discard anonymous fixes from the previous system")

	var/list/station_levels = SSmapping.levels_by_trait(ZTRAIT_STATION)
	TEST_ASSERT(length(station_levels), "The map must contain a station level")
	var/turf/station_tile = locate(10, 10, station_levels[1])
	var/obj/machinery/computer/stationtrauma_station_radar/traffic = allocate(/obj/machinery/computer/stationtrauma_station_radar, station_tile)
	traffic.set_machine_stat(traffic.machine_stat & ~NOPOWER)
	traffic.radar_network = test_sector
	test_sector.station_radar_machines |= traffic
	test_sector.ready = TRUE
	site.id = "traffic:station"
	test_sector.sites[site.id] = site
	TEST_ASSERT(test_sector.sample_station_radar(), "The station radar should sample with the console online")
	var/datum/stationtrauma_overmap/station_sensor/station_radar = test_sector.station_radar
	TEST_ASSERT(station_radar.radar_online(), "The station radar should come online with the console")
	target.pos_x = station_radar.pos_x + reach * 1.6
	target.pos_y = station_radar.pos_y
	station_radar.next_listen = world.time
	test_sector.sample_station_radar()
	TEST_ASSERT(station_radar.ship_observations["private-shuttle-key"], "Station passive range should exceed ship active range")
	target.test_visibility = 0.05
	TEST_ASSERT(!station_radar.radar_sees(target, station_radar.passive_radar_range(), TRUE), "Station range must respect stealth")
	TEST_ASSERT(test_sector.sample_station_radar(active = TRUE), "A ready station radar can send an active pulse")
	TEST_ASSERT(!test_sector.sample_station_radar(active = TRUE), "The station pulse needs to recharge")
	traffic.set_machine_stat(traffic.machine_stat | NOPOWER)
	TEST_ASSERT(!station_radar.radar_online(), "Power loss must shut down the station radar")
	target.test_visibility = 1

	var/obj/machinery/computer/stationtrauma_stealth/cloak = allocate(/obj/machinery/computer/stationtrauma_stealth, get_turf(ship))
	cloak.connect_to_shuttle(FALSE, ship)
	TEST_ASSERT(cloak.enable_cloak(), "A powered hull can engage a standard installation")
	navigation.reveal_weapon_discharge()
	TEST_ASSERT(!cloak.cloaked && !cloak.enable_cloak(), "Actual discharge triggers the normal cooldown")
	cloak.ready_at = world.time
	TEST_ASSERT(cloak.enable_cloak(), "The installation can restart after its cooldown")
	cloak.set_machine_stat(cloak.machine_stat | NOPOWER)
	TEST_ASSERT(!cloak.cloaked && cloak.ready_at > world.time, "Power loss must cancel the active installation and start cooldown")
	var/obj/machinery/computer/stationtrauma_stealth/syndicate/syndicate = allocate(/obj/machinery/computer/stationtrauma_stealth/syndicate, get_turf(ship))
	syndicate.connect_to_shuttle(FALSE, ship)
	TEST_ASSERT(syndicate.enable_cloak(), "The Syndicate installation can engage")
	navigation.reveal_weapon_discharge()
	TEST_ASSERT(!syndicate.cloaked && syndicate.ready_at > world.time, "Discharge must start the Syndicate cooldown")
	syndicate.ready_at = world.time
	TEST_ASSERT(syndicate.enable_cloak(), "The Syndicate installation can be switched on again")
	qdel(syndicate)
	TEST_ASSERT_EQUAL(navigation.radar_visibility(), 1, "Destroying a working installation removes the masking")
	var/obj/machinery/computer/stationtrauma_stealth/admin/admin_cloak = allocate(/obj/machinery/computer/stationtrauma_stealth/admin, get_turf(ship))
	admin_cloak.connect_to_shuttle(FALSE, ship)
	TEST_ASSERT(admin_cloak.enable_cloak(), "The administrator variant can engage")
	navigation.reveal_weapon_discharge()
	TEST_ASSERT(admin_cloak.cloaked, "Discharge must not disable the administrator variant")
