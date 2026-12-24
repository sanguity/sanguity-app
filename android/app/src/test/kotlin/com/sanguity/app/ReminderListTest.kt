package com.sanguity.app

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
    ) = ReminderList.next(old, new, Still(due, unsure), now)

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
}
