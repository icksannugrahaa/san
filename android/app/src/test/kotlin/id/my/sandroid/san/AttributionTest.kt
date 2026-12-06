package id.my.sandroid.san

import org.junit.Assert.assertEquals
import org.junit.Test

class AttributionTest {
    @Test fun nameAndRepoMatchPermission() {
        assertEquals("SAN for Android", Attribution.APP_NAME)
        assertEquals("https://github.com/icksannugrahaa/san", Attribution.REPO_URL)
    }
}
