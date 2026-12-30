package iq.sijil.common

// Run on a JVM without Android, real accounts, credentials or network access.
private class Phone : NoticeDelivery(Any()) {
    var session: String? = "first"
    var recent = ""
    var transient=0
    override fun transientFailure(){ transient++ }
    var active = true
    var lookup: () -> Details? = { Details("title", "body") }
    val events = mutableListOf<String>()
    override fun sessionFor(binding: String) = if (binding == "local") session else null
    override fun delivered() = recent
    override fun remember(keys: String) { recent = keys }
    var rotate: () -> String? = { "renewed" }
    fun expired(): Nothing = throw Expired()
    override fun renew(saved: String): String? {
        events.add("renew")
        return rotate()
    }
    override fun saveSession(value: String) { session = value }
    override fun show(id: Int, details: Details?): Boolean {
        events.add(if (details == null) "alert $id" else "alert $id ${details.title} ${details.body}")
        return true
    }
    override fun fetch(saved: String, binding: String, seq: Long): Details? {
        check(saved == session && binding == "local" && seq == 5L)
        events.add("fetch")
        return lookup()
    }
    override fun isActive(id: Int) = active
    override fun replace(id: Int, details: Details) { events.add("update $id ${details.title}") }
    override fun cancel(id: Int) { events.add("cancel $id") }
}

fun main() {
    val data = mapOf("binding" to "local", "seq" to "5", "title" to "untrusted")
    Phone().apply {
        receive(emptyMap(), true)
        receive(data + ("seq" to "-1"), true)
        receive(data + ("binding" to "other"), true)
        session = null
        receive(data, true)
        check(events.isEmpty())
    }
    Phone().apply {
        lookup = { error("timeout") }
        receive(data,true)
        check(transient==1 && events==listOf("fetch") && recent.isEmpty())
        lookup = { Details("verified","call") }
        receive(data,true)
        receive(data,true)
        check(events.count{it.endsWith("verified call")}==1 && recent=="5")
    }
    Phone().apply {
        lookup = { null }
        receive(data,true)
        check(transient==0 && recent=="")
    }
    val preview = listOf("fetch", "alert 10005 ماهر مرحباً")
    Phone().apply {
        lookup = { Details("ماهر", "مرحباً") }
        receive(data + ("body" to "untrusted"), true)
        receive(data, true)
        check(events == preview && recent == "5")
    }
    Phone().apply {
        lookup = { if (session == "first") expired() else Details("ماهر", "مرحباً") }
        receive(data, true)
        check(events == listOf("fetch", "renew") + preview)
    }
    Phone().apply {
        lookup = { expired() }
        rotate = { session = "second"; "renewed" }
        receive(data, true)
        check(session == "second" && events == listOf("fetch", "renew"))
    }
    Phone().apply {
        lookup = { expired() }
        rotate = { null }
        receive(data, true)
        check(events == listOf("fetch", "renew") && recent.isEmpty() && transient==1)
    }
    Phone().apply {
        lookup = { expired() }
        receive(data, true)
        check(events == listOf("fetch", "renew", "fetch") && recent.isEmpty() && transient==1)
    }
    Phone().apply {
        lookup = { error("offline") }
        receive(data, true)
        check(events == listOf("fetch") && recent.isEmpty() && transient==1)
    }
    Phone().apply {
        lookup = { null }
        receive(data, true)
        check(events == listOf("fetch"))
    }
    for (next in listOf(null, "second")) Phone().apply {
        lookup = { session = next; Details("private", "body") }
        receive(data, true)
        check(events == listOf("fetch") && recent.isEmpty())
    }
    Phone().apply {
        lookup = { recent = "5"; Details("already shown", "body") }
        receive(data, true)
        check(events == listOf("fetch"))
    }
    // Other notifications retain their immediate generic alert and silent update.
    val first = listOf("alert 10005", "fetch")
    Phone().apply {
        lookup = { receive(data, false); Details("trusted", "body") }
        receive(data, false)
        receive(data, false)
        check(events == first + "update 10005 trusted")
    }
    Phone().apply {
        receive(emptyMap(), false)
        receive(data + ("seq" to "-1"), false)
        receive(data + ("binding" to "other"), false)
        session = null
        receive(data, false)
        check(events.isEmpty())
    }
    Phone().apply {
        lookup = { error("timeout") }
        receive(data, false)
        check(events == first)
    }
    Phone().apply {
        lookup = { null }
        receive(data, false)
        check(events == first + "cancel 10005")
    }
    for (next in listOf("second", null)) Phone().apply {
        lookup = { session = next; Details("private", "body") }
        receive(data, false)
        check(events == first)
    }
    Phone().apply {
        lookup = { active = false; Details("dismissed", "body") }
        receive(data, false)
        check(events == first)
    }
    val unseen = InboxNotice(5L, false, Details("new", "private"))
    val read = InboxNotice(6L, true, Details("read", "private"))
    val mailbox = listOf(read, unseen)
    val updates = mutableListOf<Int>()
    fun sync(previous: Long?, recent: String = "") =
        observeNotices(previous, mailbox, recent) { id, details ->
            check(details.title == "new")
            updates.add(id)
            true
        }
    check(sync(null).through == 6L && updates.isEmpty()) // no replay at first login
    val returned = observeNotices(0L, mailbox, "", resuming = true) { _, _ ->
        error("background notifications must not ring again on resume")
    }
    check(returned.through == 6L)
    val tagged = observeNotices(0L, mailbox, "", trayTags = setOf("sijil-5")) { _, _ ->
        error("already displayed by the system")
    }
    check(tagged.through == 6L && tagged.recent == "5")
    val delivery = sync(0L)
    check(updates == listOf(10005) && delivery.through == 6L)
    check(sync(6L).through == 6L && updates.size == 1)
    Phone().apply {
        recent = delivery.recent
        receive(data, false)
        check(events.isEmpty()) // late FCM after inbox sync
    }
    Phone().apply {
        receive(data, false)
        sync(0L, recent)
        check(updates.size == 1) // inbox sync after FCM
    }
    sync(0L, "local/5") // pre-upgrade deduplication keys
    check(updates.size == 1)
    check(sync(9L).through == 9L)
    val pkg = "iq.sijil.worker"
    check(migrateSound(pkg, "android.resource://$pkg/2131623937"))
    check(!migrateSound(pkg, null))
    check(!migrateSound(pkg, "content://media/12"))
    check(!migrateSound(pkg, "android.resource://other/123"))
    check(!migrateSound(pkg, "android.resource://$pkg/raw/notification"))
    println("Notification delivery and channel migration checks passed")
}
