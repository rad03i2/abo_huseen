package iq.sijil.common

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import java.security.MessageDigest
import java.security.SecureRandom
import javax.crypto.KeyGenerator
import javax.crypto.Mac
import javax.crypto.SecretKey

internal class PinStore(context: Context) {
    private val prefs = context.getSharedPreferences("sijil_lock_v1", Context.MODE_PRIVATE)
    private val random = SecureRandom()
    private fun randomId() = ByteArray(32).also { random.nextBytes(it) }.joinToString("") { "%02x".format(java.util.Locale.ROOT, it) }

    // Key material never leaves Android Keystore. The verifier is unique per account and PIN change.
    private fun tag(user: String, salt: String, pin: String): ByteArray {
        require(pin.matches(Regex("[0-9]{4}")))
        val alias = "sijil.lock.v1"
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val key = store.getKey(alias, null) as? SecretKey ?: KeyGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_HMAC_SHA256, "AndroidKeyStore"
        ).apply {
            init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_SIGN or KeyProperties.PURPOSE_VERIFY).build())
        }.generateKey()
        return Mac.getInstance("HmacSHA256").apply { init(key) }.doFinal("$user:$salt:$pin".toByteArray())
    }
    @Synchronized
    fun run(method: String, args: Map<*,*>): Any {
        val user = (args["user"] as String).also { require(it.isNotBlank()) }
        val id = "v1:$user:"
        val pin = args["pin"] as? String ?: ""
        val enabled = prefs.contains(id+"tag")
        val delays = setOf(0,30,60,120,300)
        if (method == "delay") return prefs.getInt(id+"seconds",30).takeIf { it in delays } ?: 30
        if (method == "status") {
            return enabled
        }
        if (method == "device") {
            require(enabled)
            return prefs.getString(id+"device", null) ?: error("device")
        }
        if (method == "set") {
            val salt = randomId()
            val verifier = Base64.encodeToString(tag(user, salt, pin), Base64.NO_WRAP)
            check(prefs.edit().putString(id+"salt",salt).putString(id+"device",randomId())
                .putString(id+"tag",verifier).remove(id+"errors").remove(id+"until").commit())
            return true
        }
        require(method in setOf("check","disable","setDelay"))
        check(enabled)
        val now = System.currentTimeMillis()
        if (prefs.getLong(id+"until",0) > now) return false
        val correct = MessageDigest.isEqual(Base64.decode(prefs.getString(id+"tag",""),Base64.NO_WRAP),
            tag(user, prefs.getString(id+"salt",null)!!, pin))
        if (!correct) {
            val errors = prefs.getInt(id+"errors",0)+1
            val delay = if (errors < 5) 0L else 30000L shl ((errors-5).coerceAtMost(5))
            check(prefs.edit().putInt(id+"errors",errors).putLong(id+"until",now+delay).commit())
            return false
        }
        val edit = prefs.edit().remove(id+"errors").remove(id+"until")
        if (method == "setDelay") {
            val seconds = args["seconds"] as Int
            require(seconds in delays)
            edit.putInt(id+"seconds",seconds)
        }
        if (method == "disable") {
            edit.remove(id+"seconds")
            edit.remove(id+"tag").remove(id+"salt").remove(id+"device")
        }
        check(edit.commit())
        return true
    }
}
