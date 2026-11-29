package com.vidora.vidora

import org.junit.Assert.assertEquals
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
}
