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

    private fun next(
        old: List<Reminder>, new: List<Reminder> = emptyList(), due: Set<String> = emptySet(), unsure: Set<Long> = emptySet(),
        now: Long = eight + 2 * 60_000,
    ) = ReminderList.next(Kept(old, "UTC"), Answer(new, due.map { one(it) }, unsure, "UTC"), now).all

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
        val early = one("early", eight - hour, shown = eight + 1000)
        val brought = one("brought", eight, shown = eight + 1000)
        assertEquals(listOf(early, one("brought")), ReminderList.byClock(listOf(early, brought), eight - 1))
        assertEquals(listOf(early, brought), ReminderList.byClock(listOf(early, brought), eight))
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
        val yorks = Kept(listOf(one("eight in York", twelfth + 13 * hour)), york)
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
    fun `a flight west - one of the same clock time that came at another moment makes no second sound`() {
        val londons = Kept(listOf(one("eight in London", twelfth + 8 * hour)), london)
        val (first, shown) = shows(londons, twelfth + 8 * hour)
        assertEquals(listOf("eight in London"), first)
        val now = twelfth + 22 * hour // 17:00 in New York
        val eight = one("eight in York", twelfth + 13 * hour)
        // Swiped away, or tapped: the dose taken then may count for another time here, and the engine says that this one is due.
        // So it shows, without a sound
        val gone = ReminderList.next(shown.without("eight in London"), answer(york, eight), now)
        assertEquals(listOf(eight.copy(shown = now), "later"), listOf(gone.all[0], gone.all[1].id))
        assertEquals(listOf("eight in York"), ReminderList.lost(gone.all, emptySet(), now).map { it.id })
        assertEquals(emptyList<String>(), shows(gone, now).first)
        // Swiped away too, it has come at its moment here, also in a time zone of another name
        assertEquals(listOf("later"), ReminderList.next(gone.without("eight in York"), answer("America/Toronto", eight), now).all.map { it.id })
        // It shows still: the new one takes its place without a sound, as one that was brought
        val stays = ReminderList.next(shown, answer(york, eight), now)
        assertEquals(listOf(eight.copy(shown = twelfth + 8 * hour), "later"), listOf(stays.all[0], stays.all[1].id))
        assertEquals(listOf("eight in York"), ReminderList.lost(stays.all, emptySet(), now).map { it.id })
        // Another person's at the same time, and another time of the same person's, never came
        val others = arrayOf(one("hers", twelfth + 13 * hour, maya), one("nine", twelfth + 14 * hour), one("backup", twelfth + 13 * hour, null))
        assertEquals(listOf("hers", "nine", "backup"), shows(ReminderList.next(shown, answer(york, eight, *others), now), now).first)
    }

    @Test
    fun `there and back with nothing logged - home's take the places of those that show, and one still ahead there goes`() {
        val hours = listOf(8, 10, 12)
        fun yorks(which: List<Int>) = which.map { one("$it in York", twelfth + (it + 5) * hour) }
        fun londons(which: List<Int>) = which.map { one("$it in London", twelfth + it * hour) }
        // 8:00 and 10:00 came in New York, and were tapped
        val came = shows(Kept(yorks(hours), york), twelfth + 15 * hour).second.without("8 in York").without("10 in York")
        val now = twelfth + 15 * hour + 10 * 60_000
        val (first, there) = shows(ReminderList.next(came, answer(london, *londons(hours).toTypedArray()), now), now)
        assertEquals(listOf("12 in London"), first)
        assertEquals(listOf("8 in London", "10 in London", "12 in London"), there.all.filter { it.shown != 0L }.map { it.id })
        val home = Answer(yorks(listOf(12)), yorks(listOf(8, 10)), emptySet(), york)
        val back = ReminderList.next(there, home, now)
        assertEquals(listOf("8 in York", "10 in York"), back.all.filter { it.shown != 0L }.map { it.id })
        assertEquals(emptyList<String>(), shows(back, now).first) // no sound
        assertEquals(listOf("12 in York"), shows(back, twelfth + 17 * hour).first)
        // Cleared away there first, none comes back at home: they came at these very moments
        val cleared = there.without("8 in London").without("10 in London").without("12 in London")
        assertEquals(listOf("12 in York"), ReminderList.next(cleared, home, now).all.map { it.id })
    }

    @Test
    fun `one that came at the very moment of what is due here does not come again, whatever the clock said`() {
        // London's 13:00, swiped away in New York, where it's 8:00 and the app was closed
        val moment = twelfth + 13 * hour
        val came = shows(Kept(listOf(one("a", moment)), london), moment).second.without("a")
        val now = moment + 5 * 60_000
        assertEquals(listOf("later"), ReminderList.next(came, answer(york, one("a", moment)), now).all.map { it.id })
        assertEquals(listOf("hers"), shows(ReminderList.next(came, answer(york, one("hers", moment, maya)), now), now).first)
    }

    @Test
    fun `the notice - only where a dose's reminder still ahead comes at another time by the clock here`() {
        val kept = Kept(listOf(one("a", twelfth + 13 * hour)), york)
        fun says(kept: Kept, here: String, now: Long = twelfth) = ReminderList.isElsewhere(kept, here, now)
        assertEquals(listOf(true, false, false), listOf(london, york, "America/Toronto").map { says(kept, it) })
        assertEquals(false, says(kept.copy(all = kept.all.map { it.copy(profile = null) }), london)) // a backup's
        assertEquals(false, says(kept, london, twelfth + 13 * hour)) // none ahead
        assertEquals(false, says(kept.copy(zone = null), london)) // nobody knows
        // The app has asked the engine for this zone. An answer that still goes by the one before leaves it
        fun asked(zone: String) = ReminderList.next(kept.copy(here = london), answer(zone), twelfth)
        assertEquals(listOf(false, true), listOf(london, york).map { says(asked(it), london) })
        assertEquals(london, asked(london).here) // so that one swiped away stays away
        // Android didn't say that the zone changed, as after a forced stop: the way home is news all the same
        assertEquals(london, ReminderList.next(kept.copy(here = york), answer(london), twelfth).here)
        assertEquals(london, ReminderList.next(kept.copy(here = london), answer(york), twelfth).here)
    }

    @Test
    fun `zone and clock put right at once - what showed by the wrong ones is shown again`() {
        // In London, with New York's zone and the clock 5 hours ahead
        val noon = one("noon in York", twelfth + 17 * hour)
        val (first, shown) = shows(Kept(listOf(noon), york), twelfth + 17 * hour)
        assertEquals(listOf("noon in York"), first)
        val now = twelfth + 12 * hour + 60_000
        val woken = shown.copy(all = ReminderList.byClock(shown.all, now)) // the receiver first, as on a phone
        val next = ReminderList.next(woken, answer(london, one("noon in London", twelfth + 12 * hour)), now)
        assertEquals(listOf("noon in London"), shows(next, now).first)
    }

    @Test
    fun `what came is known for two days, through every answer of the same records, and forgotten with them`() {
        val came = shows(Kept(listOf(one("a", twelfth)), london), twelfth).second.without("a")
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
}
