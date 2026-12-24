package com.sanguity.app

import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Test

/** Which reminders the phone keeps, brings and brings back: the rules of PhoneReminders.kt that need no phone. */
class ReminderListTest {
    private val hour = 60 * 60_000L
    private val eight = 1_797_000_000_000
    private val ben = 1L
    private val maya = 2L

    private fun one(id: String, at: Long = eight, profile: Long? = ben, shown: Long = 0) = Reminder(id, at, "Said.", profile, shown)

    /** As it's kept, set in the [zone]. */
    private fun set(id: String, at: Long = eight, zone: String = "UTC", profile: Long? = ben, shown: Long = 0) =
        ReminderList.clocked(one(id, at, profile, shown), zone)

    private fun next(
        old: List<Reminder>, new: List<Reminder> = emptyList(), due: Set<String> = emptySet(), unsure: Set<Long> = emptySet(),
        now: Long = eight + 2 * 60_000,
    ) = ReminderList.next(Kept(old, "UTC"), Answer(new, due.map { one(it) }, unsure, "UTC"), now).all.map { it.copy(clock = null) }

    @Test
    fun `one still ahead that the answer has no more goes, whatever else it says`() {
        val ahead = one("a", eight + hour)
        assertEquals(emptyList<Reminder>(), next(listOf(ahead), due = setOf("a"), unsure = setOf(ben)))
    }

    @Test
    fun `one whose moment has come stays as it was while it is due, brought or not, and goes once it is not`() {
        for (it in listOf(one("a"), one("a", shown = eight + 60_000), one("a", eight - 11 * hour, shown = eight - 11 * hour))) {
            assertEquals(listOf(it), next(listOf(it), due = setOf("a", "b")))
            assertEquals(emptyList<Reminder>(), next(listOf(it), due = setOf("b")))
        }
    }

    @Test
    fun `one dose logged, or one person taken away, takes no other due reminder with it`() {
        val seven = one("seven", eight - hour, shown = eight - hour)
        val late = one("eight")
        val hers = one("hers", profile = maya)
        val backup = one("backup", profile = null)
        assertEquals(listOf(late, hers, backup), next(listOf(seven, late, hers, backup), due = setOf("eight", "hers", "backup")))
        assertEquals(listOf(late), next(listOf(late, hers), due = setOf("eight")))
    }

    @Test
    fun `what has come of a person whose doses cannot be told stays for 12 hours`() {
        val old = one("old", eight - 13 * hour)
        val shown = one("shown", eight - 11 * hour, shown = eight - 11 * hour)
        val others = one("others", profile = maya)
        val backup = one("backup", profile = null)
        assertEquals(listOf(shown), next(listOf(old, shown, others, backup), unsure = setOf(ben)))
    }

    @Test
    fun `one that came while the engine was answering stays brought, and one set for later is to come again`() {
        val was = one("a", shown = eight + 1000)
        assertEquals(listOf(was), next(listOf(was), listOf(one("a"))))
        val later = one("a", eight + hour)
        assertEquals(listOf(later), next(listOf(was), listOf(later)))
        assertEquals(listOf(one("a")), next(listOf(was), listOf(one("a")), now = eight - hour))
    }

    @Test
    fun `never more than 64 are set`() {
        val all = (1..99).map { one("n$it", eight + it * hour) }
        assertEquals(all.take(64), next(emptyList(), all))
    }

    @Test
    fun `brought from its moment on, for 12 hours, and once`() {
        val it = one("a")
        assertEquals(
            listOf(false, true, true, false),
            listOf(eight - 1, eight, eight + 12 * hour, eight + 12 * hour + 1).map { now -> ReminderList.isDue(it, now) },
        )
        assertEquals(false, ReminderList.isDue(it.copy(shown = eight), eight + hour))
    }

    @Test
    fun `the clock put back - what was brought is to come again where its moment is ahead`() {
        val kept = Kept(listOf(set("early", eight - hour, shown = eight + 1000), set("brought", shown = eight + 1000)), "UTC")
        val back = ReminderList.here(kept, "UTC", eight - 1)
        assertEquals(kept.all[0], back.all[0])
        assertEquals(set("brought"), back.all[1])
        assertEquals(listOf("brought"), shows(back, eight).first)
        assertEquals(kept, ReminderList.here(kept, "UTC", eight))
    }

    @Test
    fun `the clock put forward - what it passes over comes, up to 12 hours late`() {
        val kept = Kept(listOf(set("a"), set("b", eight + 5 * hour), set("c", eight + 20 * hour)), "UTC")
        val now = eight + 13 * hour
        assertEquals(kept, ReminderList.here(kept, "UTC", now))
        assertEquals(listOf("b"), shows(kept, now).first)
    }

    @Test
    fun `after an update or a restart - back is what was brought, is less than 12 hours old and does not show`() {
        val all = listOf(
            one("shows", shown = eight), one("lost", shown = eight), one("not yet"),
            one("old", eight - 13 * hour, shown = eight - 13 * hour), one("ahead", eight + hour, shown = eight),
        )
        assertEquals(listOf("lost"), ReminderList.lost(all, setOf("shows"), eight + 60_000).map { it.id })
    }

    // What the clock says, in New York and in London: 5 hours apart
    private val york = "America/New_York"
    private val london = "Europe/London"
    private val twelfth = at("2026-12-12T00:00:00Z") // midnight in London

    private fun at(moment: String) = Instant.parse(moment).toEpochMilli()

    private fun answer(zone: String?, vararg due: Reminder) = Answer(listOf(one("later", twelfth + 90 * hour)), due.toList(), emptySet(), zone)

    /** As the phone does at each answer: those that are to come are brought. */
    private fun shows(kept: Kept, now: Long): Pair<List<String>, Kept> {
        val due = kept.all.filter { ReminderList.isDue(it, now) }.map { it.id }
        return due to kept.bringing(due.toSet(), now)
    }

    @Test
    fun `a flight east - what is over there and never came is shown, once, and not at an ordinary opening`() {
        val yorks = Kept(listOf(set("eight in York", twelfth + 13 * hour, york)), york)
        val eight = one("eight in London", twelfth + 8 * hour)
        val now = twelfth + 10 * hour
        val (there, kept) = shows(ReminderList.next(yorks, answer(london, eight), now), now)
        assertEquals(listOf("eight in London"), there)
        assertEquals(listOf("eight in London", "later"), kept.all.map { it.id })
        assertEquals(emptyList<String>(), shows(ReminderList.next(kept, answer(london, eight), now + hour), now + hour).first)
        // The same answer where the zone is the one of before, or nobody knows one of them: as at any opening
        for ((was, zone) in listOf(london to london, null to london, york to null)) {
            assertEquals(emptyList<String>(), shows(ReminderList.next(yorks.copy(zone = was), answer(zone, eight), now), now).first)
        }
        // Later than 12 hours it's another day's
        val late = twelfth + 20 * hour + 1
        assertEquals(emptyList<String>(), shows(ReminderList.next(yorks, answer(london, eight), late), late).first)
    }

    @Test
    fun `a flight west - what came by the clock of before does not come twice`() {
        val londons = Kept(listOf(set("eight in London", twelfth + 8 * hour, london)), london)
        val (first, shown) = shows(londons, twelfth + 8 * hour)
        assertEquals(listOf("eight in London"), first)
        val now = twelfth + 22 * hour // 17:00 in New York
        val eight = one("eight in York", twelfth + 13 * hour)
        // Swiped away, or tapped
        val gone = ReminderList.next(shown.without("eight in London"), answer(york, eight), now)
        assertEquals(listOf("later"), gone.all.map { it.id })
        // It shows still: the new one takes its place without a sound, as one that was brought
        val stays = ReminderList.next(shown, answer(york, eight), now)
        assertEquals(listOf(eight.copy(shown = twelfth + 8 * hour, clock = "2026-12-12T08:00"), "later"), listOf(stays.all[0], stays.all[1].id))
        assertEquals(listOf("eight in York"), ReminderList.lost(stays.all, emptySet(), now).map { it.id })
        // Another person's at the same time, and another time of the same person's, never came
        val others = arrayOf(one("hers", twelfth + 13 * hour, maya), one("nine", twelfth + 14 * hour), one("backup", twelfth + 13 * hour, null))
        assertEquals(listOf("hers", "nine", "backup"), shows(ReminderList.next(shown, answer(york, eight, *others), now), now).first)
    }

    @Test
    fun `zone and clock put right at once - what showed by the wrong ones is shown again`() {
        // In London, with New York's zone and the clock 5 hours ahead
        val (first, shown) = shows(Kept(listOf(set("noon in York", twelfth + 17 * hour, york)), york), twelfth + 17 * hour)
        assertEquals(listOf("noon in York"), first)
        val now = twelfth + 12 * hour + 60_000
        val woken = ReminderList.here(shown, york, now) // the receiver first, as on a phone: the clock, then the zone
        val next = ReminderList.next(woken, answer(london, one("noon in London", twelfth + 12 * hour)), now)
        assertEquals(listOf("noon in London"), shows(next, now).first)
        // The zone after it, with the app closed: that one is over here, so it waits for the engine. Both at once: it shows on
        val zoneToo = ReminderList.here(woken, london, now)
        assertEquals(emptyList<String>(), shows(zoneToo, now).first)
        assertEquals(listOf("noon in London"), shows(ReminderList.next(zoneToo, answer(london, one("noon in London", twelfth + 12 * hour)), now), now).first)
        val atOnce = ReminderList.here(shown, london, now).all.single()
        assertEquals(twelfth + 12 * hour to twelfth + 17 * hour, atOnce.at to atOnce.shown)
    }

    @Test
    fun `what came is known for two days, through every answer of the same records, and forgotten with them`() {
        val came = shows(Kept(listOf(set("a", twelfth, london)), london), twelfth).second.without("a")
        fun known(now: Long) = ReminderList.next(came, answer(london), now).brought.map { it.clock }
        assertEquals(listOf("2026-12-12T00:00"), known(twelfth + 48 * hour))
        assertEquals(emptyList<String>(), known(twelfth + 48 * hour + 1))
        assertEquals(emptyList<String>(), known(twelfth - 1)) // the clock was put back: it's to come again
        assertEquals(london, ReminderList.next(came, answer(null), twelfth + hour).zone)
        assertEquals(Kept(), ReminderList.next(came, Answer(emptyList(), emptyList(), emptySet(), null), twelfth))
    }

    @Test
    fun `a zone nobody knows breaks nothing, and rather shows one too many`() {
        val now = twelfth + 10 * hour
        val eight = one("eight", twelfth + 8 * hour)
        val kept = Kept(listOf(one("a", now - hour, shown = now - hour)), "Mars/Olympus")
        assertEquals(listOf("eight"), shows(ReminderList.next(kept, answer(london, eight), now), now).first)
        val (there, then) = shows(ReminderList.next(kept.copy(zone = london), answer("Mars/Olympus", eight), now), now)
        assertEquals(listOf("eight") to emptyList<Brought>(), there to then.brought)
    }

    // With the app closed: nobody asks the engine, and the receiver goes by the clock's times alone

    private val tokyo = "Asia/Tokyo"

    private fun here(kept: Kept, zone: String, now: Long) = ReminderList.here(kept, zone, now)

    private fun momentsOf(kept: Kept) = kept.all.map { Instant.ofEpochMilli(it.at).toString() }

    /** Eight in the morning of the 12th and of the 13th, and a backup at ten on the 12th, all as set in the [zone]. */
    private fun mornings(zone: String): Kept {
        fun at(clock: String) = ReminderList.moment(clock, zone)!!
        return Kept(
            listOf(
                set("12th", at("2026-12-12T08:00"), zone), set("backup", at("2026-12-12T10:00"), zone, profile = null),
                set("13th", at("2026-12-13T08:00"), zone),
            ),
            zone,
        )
    }

    @Test
    fun `closed, a flight west - each comes at its time by the clock there, the backup's too, and once`() {
        val landed = at("2026-12-11T22:00:00Z") // the 12th, 7:00 in Tokyo, and 17:00 the day before in New York
        val there = here(mornings(tokyo), york, landed)
        assertEquals(listOf("2026-12-12T13:00:00Z", "2026-12-12T15:00:00Z", "2026-12-13T13:00:00Z"), momentsOf(there))
        assertEquals(emptyList<String>(), shows(there, at("2026-12-11T23:00:00Z")).first) // Tokyo's 8:00
        val (first, then) = shows(there, at("2026-12-12T13:00:00Z"))
        assertEquals(listOf("12th"), first)
        assertEquals(listOf("backup"), shows(then, at("2026-12-12T15:00:00Z")).first)
        // The engine's own of that dose takes its place, as brought: no second sound
        val eight = one("12th in York", at("2026-12-12T13:00:00Z"))
        val opened = ReminderList.next(then, answer(york, eight), at("2026-12-12T13:05:00Z"))
        assertEquals("12th in York" to at("2026-12-12T13:00:00Z"), opened.all[0].id to opened.all[0].shown)
        assertEquals(listOf("12th in York", "later"), opened.all.map { it.id })
        // It came as the engine was answering, so that has it among those ahead: the same
        val met = ReminderList.next(then, Answer(listOf(eight), emptyList(), emptySet(), york), at("2026-12-12T13:00:01Z"))
        assertEquals(listOf(at("2026-12-12T13:00:00Z")), met.all.map { it.shown })
        // Swiped away there: it doesn't come back
        assertEquals(listOf("later"), ReminderList.next(then.without("12th"), answer(york, eight), at("2026-12-12T13:05:00Z")).all.map { it.id })
    }

    @Test
    fun `closed, a flight west - one that came before it does not come again there, unless the engine says so`() {
        val (first, came) = shows(mornings(tokyo), at("2026-12-11T23:00:00Z"))
        assertEquals(listOf("12th"), first)
        val now = at("2026-12-12T01:30:00Z") // 20:30 the day before
        val there = here(came, york, now)
        assertEquals(came.all[0], there.all[0]) // it shows on
        assertEquals(emptyList<String>(), shows(there, at("2026-12-12T13:00:00Z")).first)
        assertEquals(listOf("backup"), shows(there, at("2026-12-12T15:00:00Z")).first)
        assertEquals(emptyList<String>(), shows(here(came.without("12th"), york, now), at("2026-12-12T13:00:00Z")).first)
        val opened = ReminderList.next(there, Answer(listOf(one("12th in York", at("2026-12-12T13:00:00Z"))), emptyList(), emptySet(), york), now)
        assertEquals(emptyList<String>(), shows(opened, now).first)
        assertEquals(listOf("12th in York"), shows(opened, at("2026-12-12T13:00:00Z")).first)
    }

    @Test
    fun `closed, a flight east - what it passes over waits for the engine, and comes if that says it is due`() {
        val now = at("2026-12-12T10:30:00Z") // 5:30 in New York
        val there = here(mornings(york), london, now)
        assertEquals(listOf("2026-12-12T08:00:00Z", "2026-12-12T10:00:00Z", "2026-12-13T08:00:00Z"), momentsOf(there))
        assertEquals(listOf(true, true, false), there.all.map { it.passed })
        for (later in listOf(now, at("2026-12-12T13:00:00Z"))) assertEquals(emptyList<String>(), shows(here(there, london, later), later).first)
        assertEquals(listOf("13th"), shows(there, at("2026-12-13T08:00:00Z")).first)
        val eight = one("12th in London", at("2026-12-12T08:00:00Z"))
        val (first, then) = shows(ReminderList.next(there, answer(london, eight), now), now)
        assertEquals(listOf("12th in London"), first)
        assertEquals(emptyList<String>(), shows(ReminderList.next(then, answer(london, eight), now), now).first)
        assertEquals(listOf("later"), ReminderList.next(there, answer(london), now).all.map { it.id }) // a dose of before counts for it
    }

    @Test
    fun `closed, back again before it was opened - what was passed over comes at home`() {
        val away = here(mornings(york), london, at("2026-12-12T10:30:00Z"))
        val home = here(away, york, at("2026-12-12T11:00:00Z"))
        assertEquals(mornings(york), home)
        assertEquals(listOf("12th"), shows(home, at("2026-12-12T13:00:00Z")).first)
        // Back only after that: it never came, so it does once the engine says that it stands, by the id it had
        val now = at("2026-12-12T14:00:00Z")
        val late = here(away, york, now)
        assertEquals(emptyList<String>(), shows(late, now).first)
        assertEquals(listOf("12th"), shows(ReminderList.next(late, answer(york, one("12th", at("2026-12-12T13:00:00Z"))), now), now).first)
        // Nor can it tell whose are due: then rather one too many
        val unsure = Answer(emptyList(), emptyList(), setOf(ben), york)
        assertEquals(listOf("12th"), shows(ReminderList.next(late, unsure, now), now).first)
    }

    @Test
    fun `one that was late as the zone changed comes at once where its time is over, and else at its time`() {
        val now = at("2026-12-12T13:05:00Z") // New York's 8:00, and Android hasn't brought it yet
        assertEquals(listOf("12th"), shows(here(mornings(york), london, now), now).first)
        val there = here(mornings(york), "America/Chicago", now)
        assertEquals(emptyList<String>(), shows(there, now).first)
        assertEquals(listOf("12th"), shows(there, at("2026-12-12T14:00:00Z")).first)
    }

    @Test
    fun `of a person whose doses cannot be told, one dose never shows as two`() {
        val now = at("2026-12-12T13:05:00Z")
        val came = shows(here(mornings(tokyo), york, at("2026-12-11T22:00:00Z")), now).second
        val answer = Answer(emptyList(), listOf(one("12th in York", at("2026-12-12T13:00:00Z"))), setOf(ben), york)
        val next = ReminderList.next(came, answer, now)
        assertEquals(listOf("12th in York" to now), next.all.map { it.id to it.shown })
    }

    @Test
    fun `an answer by the zone before the change - each still comes by the clock here`() {
        val now = at("2026-12-12T10:30:00Z")
        val home = mornings(york)
        val late = Answer(home.all.map { it.copy(clock = null) }, emptyList(), emptySet(), york)
        assertEquals(here(home, london, now), here(ReminderList.next(here(home, london, now), late, now), london, now))
    }

    @Test
    fun `the night the clocks change - a time they skip is the moment they do, and one that comes twice is its first`() {
        fun moment(clock: String, zone: String) = Instant.ofEpochMilli(ReminderList.moment(clock, zone)!!).toString()
        assertEquals("2027-03-14T07:00:00Z", moment("2027-03-14T02:30", york)) // 3:00 there
        assertEquals("2027-11-07T05:30:00Z", moment("2027-11-07T01:30", york))
        // Set in London, and there by then
        val half = ReminderList.moment("2027-03-14T02:30", london)!!
        val there = here(Kept(listOf(set("a", half, london)), london), york, half - 48 * hour)
        assertEquals(listOf("2027-03-14T07:00:00Z"), momentsOf(there))
        assertEquals(half, here(there, london, half - 47 * hour).all.single().at) // the clock's time is kept as it was
        // In the second hour nothing comes a second time, nor does it wait for that one
        val first = at("2027-11-07T05:30:00Z")
        val (once, came) = shows(Kept(listOf(set("b", first, york)), york), first)
        assertEquals(listOf("b"), once)
        assertEquals(emptyList<String>(), shows(here(came, york, first + hour), first + hour).first)
    }

    @Test
    fun `restarted in the new zone, or updated from a version that kept no clock times - as at a change`() {
        // read() gives each its clock's time, by the zone they were set for
        val old = ReminderList.clocked(one("12th", ReminderList.moment("2026-12-12T08:00", tokyo)!!), tokyo)
        assertEquals("2026-12-12T08:00", old.clock)
        assertEquals(listOf("2026-12-12T13:00:00Z"), momentsOf(here(Kept(listOf(old), tokyo), york, at("2026-12-11T22:00:00Z"))))
        // And where that isn't known it keeps its moment
        val none = Kept(listOf(ReminderList.clocked(one("12th"), null)))
        assertEquals(none.all, here(none, york, eight - hour).all)
        assertEquals(listOf("12th"), shows(here(none, york, eight), eight).first)
        assertEquals(mornings(tokyo).all, here(mornings(tokyo), "Mars/Olympus", eight - 99 * hour).all)
    }

    @Test
    fun `the notice - only where a dose's reminder that has not come has another moment`() {
        val now = at("2026-12-11T12:00:00Z")
        fun says(kept: Kept, zone: String, at: Long = now) = ReminderList.isElsewhere(here(kept, zone, at), at)
        assertEquals(listOf(true, false), listOf(london, york).map { says(mornings(york), it) })
        assertEquals(false, says(mornings("Europe/Paris"), "Europe/Berlin"))
        val home = mornings(york)
        assertEquals(false, says(home.copy(all = home.all.filter { it.profile == null }), london))
        assertEquals(false, says(home.copy(all = home.all.map { it.copy(shown = it.at) }), london, at("2026-12-14T00:00:00Z")))
        assertEquals(true, says(home.copy(all = home.all.take(1)), london, at("2026-12-12T10:00:00Z"))) // passed over
        assertEquals(false, says(Kept(), london))
        // The engine has worked them out for this zone
        assertEquals(false, says(ReminderList.next(here(home, london, now), answer(london), now), london))
    }
}
