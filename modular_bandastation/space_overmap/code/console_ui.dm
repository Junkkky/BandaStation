/// A physical console closes when its user leaves reach. Silicons keep their native access rules.
/obj/machinery/proc/overmap_console_status(mob/user, current_status)
	if(isAdminGhostAI(user) || issilicon(user))
		return current_status
	if(isobserver(user))
		return z && z == user.z ? ui_status_only_living(user, src) : UI_CLOSE
	return Adjacent(user) ? current_status : UI_CLOSE

/// Always update an existing window so TGUI can close it after a change in access.
/obj/machinery/proc/open_overmap_console(mob/user, datum/tgui/ui, interface, title)
	ui = SStgui.try_update_ui(user, src, ui)
	if(!ui)
		if(ui_status(user, ui_state(user)) < UI_UPDATE)
			return null
		ui = new(user, src, interface, title || name)
		if(!ui.open())
			qdel(ui)
			return null
	return ui

/// Interval of the slow refresh that keeps an idle console's clock values alive.
#define ST_OVERMAP_IDLE_REFRESH (2 SECONDS)

/// A moving scene refreshes on the normal TGUI cycle; a parked one only needs a slow heartbeat.
/obj/machinery/proc/apply_overmap_console_refresh(datum/tgui/ui)
	var/refreshing = overmap_console_refreshing()
	ui.set_autoupdate(refreshing)
	if(!refreshing)
		addtimer(CALLBACK(src, PROC_REF(overmap_console_wake)), ST_OVERMAP_IDLE_REFRESH, TIMER_UNIQUE)

/** Re-evaluate an idle console after its heartbeat delay. */
/obj/machinery/proc/overmap_console_wake()
	if(!QDELETED(src) && length(open_uis))
		SStgui.update_uis(src)

/// Publish constants that changed without reopening the window, such as a new sector chart.
/obj/machinery/proc/refresh_overmap_static_data()
	for(var/datum/tgui/ui as anything in open_uis)
		ui.send_full_update()

/// Overridden by consoles whose values only change when something happens.
/obj/machinery/proc/overmap_console_refreshing()
	return TRUE

/// Access for a list or text prompt opened from a physical console.
/datum/ui_state/overmap_console_prompt
	/// The machine that opened the prompt.
	var/datum/weakref/console_ref

/datum/ui_state/overmap_console_prompt/New(obj/machinery/computer/console)
	console_ref = WEAKREF(console)
	return ..()

/datum/ui_state/overmap_console_prompt/can_use_topic(src_object, mob/user)
	var/obj/machinery/computer/console = console_ref?.resolve()
	if(!console?.can_interact(user) || console.panel_open)
		return UI_CLOSE
	return console.overmap_console_status(user, UI_INTERACTIVE)

#undef ST_OVERMAP_IDLE_REFRESH
