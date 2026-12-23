package iq.sijil.common

// Run on a JVM without Android, real accounts, credentials or network access.
private class Phone : NoticeDelivery(Any()) {
    var session: String? = "first"
    var recent = ""
    var active = true
    var lookup: () -> Details? = { Details("title", "body") }
    val events = mutableListOf<String>()
    override fun sessionFor(binding: String) = if (binding == "local") session else null
    override fun delivered() = recent
    override fun remember(keys: String) { recent = keys }
    override fun show(id: Int): Boolean { events.add("alert $id"); return true }
    override fun fetch(saved: String, binding: String, seq: Long): Details? {
        check(saved == "first" && binding == "local" && seq == 5L)
        check(events == listOf("alert 10005"))
        events.add("fetch")
        return lookup()
    }
    override fun isActive(id: Int) = active
    override fun replace(id: Int, details: Details) { events.add("update $id ${details.title}") }
    override fun cancel(id: Int) { events.add("cancel $id") }
}

fun main() {
    val data = mapOf("binding" to "local", "seq" to "5", "title" to "untrusted")
    val first = listOf("alert 10005", "fetch")
    Phone().apply {
        lookup = { receive(data); Details("trusted", "body") }
        receive(data)
        receive(data)
        check(events == first + "update 10005 trusted")
    }
    Phone().apply {
        receive(emptyMap())
        receive(data + ("seq" to "-1"))
        receive(data + ("binding" to "other"))
        session = null
        receive(data)
        check(events.isEmpty())
    }
    Phone().apply {
        lookup = { error("timeout") }
        receive(data)
        check(events == first)
    }
    Phone().apply {
        lookup = { null }
        receive(data)
        check(events == first + "cancel 10005")
    }
    for (next in listOf("second", null)) Phone().apply {
        lookup = { session = next; Details("private", "body") }
        receive(data)
        check(events == first)
    }
    Phone().apply {
        lookup = { active = false; Details("dismissed", "body") }
        receive(data)
        check(events == first)
    }
    val pkg = "iq.sijil.worker"
    check(migrateSound(pkg, "android.resource://$pkg/2131623937"))
    check(!migrateSound(pkg, null))
    check(!migrateSound(pkg, "content://media/12"))
    check(!migrateSound(pkg, "android.resource://other/123"))
    check(!migrateSound(pkg, "android.resource://$pkg/raw/notification"))
    println("Notification delivery and channel migration checks passed")
}
