package iq.sijil.common

// Only the old app-supplied, numeric resource URI needs replacing.
// Null (silent) and user-selected tones must keep their original channel.
internal fun migrateSound(pkg: String, sound: String?): Boolean {
    val prefix = "android.resource://$pkg/"
    return sound != null && sound.startsWith(prefix) && sound.removePrefix(prefix).toIntOrNull() != null
}

internal data class Details(val title: String, val body: String, val room:String = "",val message:Long=0)

internal data class InboxNotice(val seq: Long, val read: Boolean, val details: Details)
internal data class InboxState(val through: Long, val recent: String)

// Inbox sequence numbers are global. Account switches clear the history.
// Build 7 used binding/seq, which must also suppress a repeated alert after upgrade.
private fun history(keys: String) =
    keys.split(',').mapNotNull { it.substringAfterLast('/').toLongOrNull() }

private fun notificationId(seq: Long) = (seq % 1000000000L).toInt() + 10000
private fun List<Long>.encodeHistory() = takeLast(128).joinToString(",")

internal fun observeNotices(
    previous: Long?, notices: List<InboxNotice>, delivered: String,
    resuming: Boolean = false, trayTags: Set<String> = emptySet(),
    post: (Int, Details) -> Boolean
): InboxState {
    val newest = maxOf(previous ?: 0L, notices.maxOfOrNull { it.seq } ?: 0L)
    // First sync establishes the baseline. Never replay the account's old ledger.
    if (previous == null || newest == previous) return InboxState(newest, delivered)
    val recent = history(delivered).toMutableList()
    for (item in notices.sortedBy { it.seq }) {
        if (item.read || item.seq <= previous || item.seq in recent) continue
        // Non-chat FCM posts directly to the system tray in the background. Do not
        // ring again after a notification was opened or dismissed.
        if ("sijil-" + item.seq in trayTags) recent.add(item.seq)
        else if (!resuming && post(notificationId(item.seq), item.details)) recent.add(item.seq)
    }
    return InboxState(newest, recent.encodeHistory())
}

// Keep the account checks and notification operations atomic with logout.
// Authenticated network requests run outside the lock.
internal abstract class NoticeDelivery(private val lock: Any) {
    protected abstract fun sessionFor(binding: String): String?
    protected abstract fun delivered(): String
    protected abstract fun remember(keys: String)
    protected abstract fun show(id: Int, details: Details?): Boolean
    protected abstract fun renew(saved: String): String?
    protected abstract fun saveSession(value: String)
    protected open fun transientFailure() {}
    protected class Expired : Exception()
    protected abstract fun fetch(saved: String, binding: String, seq: Long): Details?
    protected abstract fun isActive(id: Int): Boolean
    protected abstract fun replace(id: Int, details: Details)
    protected abstract fun cancel(id: Int)

    // The first visible chat card must already contain the authenticated text.
    // Realtime can win the race while we fetch. Never replace a dismissed card.
    private fun preview(binding: String, seq: Long, initial: String) {
        var saved = initial
        val details = try {
            try {
                fetch(saved, binding, seq)
            } catch (_: Expired) {
                // A remembered session may outlive its short-lived access token.
                synchronized(lock) {
                    if (seq in history(delivered())) return
                    if (sessionFor(binding) != saved) return transientFailure()
                }
                val next = renew(saved) ?: throw Expired()
                synchronized(lock) {
                    if (sessionFor(binding) != saved) return transientFailure()
                    saveSession(next)
                    saved = next
                }
                fetch(saved, binding, seq)
            } ?: return // Read, inaccessible or no longer addressed to this device.
        } catch (_: Exception) {
            // A data-only invitation must remain eligible for a verified retry.
            // Never consume its sequence with a generic placeholder.
            return transientFailure()
        }
        synchronized(lock) {
            if (sessionFor(binding) != saved) return transientFailure()
            val recent = history(delivered())
            if (seq !in recent && show(notificationId(seq), details)) {
                remember((recent + seq).encodeHistory())
            }
        }
    }

    fun receive(data: Map<String, String>, previewFirst: Boolean) {
        val binding = data["binding"] ?: return
        val seq = data["seq"]?.toLongOrNull()?.takeIf { it > 0 } ?: return
        val id = notificationId(seq)
        val saved = synchronized(lock) {
            val session = sessionFor(binding) ?: return
            val recent = history(delivered())
            if (seq in recent) return
            if (!previewFirst) {
                if (!show(id, null)) return
                remember((recent + seq).encodeHistory())
            }
            session
        }
        if (previewFirst) return preview(binding, seq, saved)
        // Offline: keep the generic alert. Explicitly absent: already read or revoked.
        val details = runCatching { fetch(saved, binding, seq) }.getOrElse { return }
        synchronized(lock) {
            if (sessionFor(binding) != saved) return
            if (details == null) cancel(id)
            else if (isActive(id)) replace(id, details)
        }
    }
}
