package iq.sijil.common

/** Each device announces its own arrival once, then only new endpoints.
 * Names and connection counts are not stable participant identifiers. */
internal class MeetingRoster {
    private var previous:Set<String>?=null
    data class Change(val names:List<String>,val left:Boolean)
    fun update(self:String,roster:Map<String,String>):Change {
        val old=previous
        previous=roster.keys.toSet()
        val joined=if(old==null) listOf(self) else roster.keys-old
        return Change(joined.mapNotNull{roster[it]}, old!=null && (old-roster.keys).isNotEmpty())
    }
    fun clear(){ previous=null }
}
