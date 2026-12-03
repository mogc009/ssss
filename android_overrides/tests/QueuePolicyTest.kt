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
    @Test fun resumeAppendsOnlyFromExactOffsetWithConsistentRange() {
        assertEquals(128L..255L, QueuePolicy.partialRange("bytes 128-255/256", 128L))
        assertEquals(128L..255L, QueuePolicy.partialRange("bytes 128-255/*", 128L))
        assertNull(QueuePolicy.partialRange("bytes 0-127/256", 128L))
        assertNull(QueuePolicy.partialRange("bytes 128-256/256", 128L))
        assertNull(QueuePolicy.partialRange("bytes 128-127/256", 128L))
        assertNull(QueuePolicy.partialRange(null, 128L))
    }
}
