package com.vidora.vidora

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class QueuePolicyTest {
    @Test fun wifiRestrictionAppliesToEveryDispatch() {
        assertEquals(emptyList<String>(), QueuePolicy.next(listOf("first"), emptySet(), 3, true, false))
    }
    @Test fun increasingCapacityStartsWaitingItemsInOrder() {
        assertEquals(listOf("b","c"), QueuePolicy.next(listOf("a","b","c","d"),setOf("a"),3,false,false))
    }
    @Test fun reducingCapacityDoesNotLaunchMoreWork() {
        assertEquals(emptyList<String>(),QueuePolicy.next(listOf("c"),setOf("a","b"),1,true,true))
    }
    @Test fun networkWaitTakesPriorityOverRetryAndClearsWhenNetworkReturns() {
        val noNetwork = QueuePolicy.networkWait(online = false, wifiOnly = true, wifi = false)
        val mobileOnly = QueuePolicy.networkWait(online = true, wifiOnly = true, wifi = false)
        assertEquals("waiting_network", QueuePolicy.nextStage(noNetwork, backingOff = true))
        assertEquals("waiting_wifi", QueuePolicy.nextStage(mobileOnly, backingOff = false))
        val wifi = QueuePolicy.networkWait(online = true, wifiOnly = true, wifi = true)
        assertNull(wifi)
        assertEquals("retry", QueuePolicy.nextStage(wifi, backingOff = true))
        assertEquals("", QueuePolicy.nextStage(wifi, backingOff = false))
    }
    @Test fun processRestartOnlyRequeuesInterruptedWorkers() {
        assertEquals("queued", QueuePolicy.restoredStatus("running"))
        assertEquals("queued", QueuePolicy.restoredStatus("queued"))
        assertEquals("paused", QueuePolicy.restoredStatus("paused"))
        assertEquals("done", QueuePolicy.restoredStatus("done"))
        assertEquals("error", QueuePolicy.restoredStatus("error"))
    }
    @Test fun defaultRouteSwitchRestartsOnlyWhenThereIsAUsableNewRoute() {
        assertEquals(true, QueuePolicy.switchRequiresResume(10L, 11L, null))
        assertEquals(false, QueuePolicy.switchRequiresResume(10L, 11L, "waiting_wifi"))
        assertEquals(false, QueuePolicy.switchRequiresResume(11L, 11L, null))
        assertEquals(false, QueuePolicy.switchRequiresResume(null, 11L, null))
        assertEquals(false, QueuePolicy.switchRequiresResume(11L, null, "waiting_network"))
    }
    @Test fun diskBudgetUsesOnlyRemainingBytesAndProtectsOtherJobsAndTheOs() {
        val margin = QueuePolicy.SPACE_MARGIN_BYTES
        assertEquals(true, QueuePolicy.diskCanFit(margin + 75L, 100L, 45L, 20L))
        assertEquals(false, QueuePolicy.diskCanFit(margin + 74L, 100L, 45L, 20L))
        assertEquals(true, QueuePolicy.diskCanFit(margin, -1L, 0L))
        assertEquals(false, QueuePolicy.diskCanFit(margin - 1, -1L, 0L))
        assertEquals(false, QueuePolicy.diskCanFit(margin, Long.MAX_VALUE, 0L, Long.MAX_VALUE))
    }
    @Test fun resumeAppendsOnlyFromExactOffsetWithConsistentRange() {
        assertEquals(128L..255L, QueuePolicy.partialRange("bytes 128-255/256", 128L))
        assertEquals(128L..255L, QueuePolicy.partialRange("bytes 128-255/*", 128L))
        assertNull(QueuePolicy.partialRange("bytes 0-127/256", 128L))
        assertNull(QueuePolicy.partialRange("bytes 128-256/256", 128L))
        assertNull(QueuePolicy.partialRange("bytes 128-127/256", 128L))
        assertNull(QueuePolicy.partialRange(null, 128L))
    }
}
