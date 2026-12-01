package com.example.spotgo_mobile_app

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import java.security.MessageDigest
import java.util.concurrent.Executors
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

private const val KEYSTORE = "AndroidKeyStore"
private const val KEY_ALIAS = "spotgo_admin_catalog_cache"
private const val IV_SIZE = 12
private const val MAX_ENTRY_BYTES = 256 * 1024
private const val MAX_ENTRIES = 24
private val catalogExecutor = Executors.newSingleThreadExecutor()

internal fun registerCatalogCache(context: Context, messenger: BinaryMessenger) {
    val preferences = context.getSharedPreferences("spotgo_admin_catalog", Context.MODE_PRIVATE)
    MethodChannel(messenger, "spotgo/admin-catalog")
        .setMethodCallHandler { call, result ->
            val scope = call.argument<String>("scope")
            if (scope.isNullOrBlank()) {
                result.success(null)
                return@setMethodCallHandler
            }
            val prefix = "${digest(scope)}."
            val key = call.argument<String>("key")?.let { prefix + digest(it) }
            catalogExecutor.execute {
                try {
                    when (call.method) {
                        "read" -> {
                            val ageLimit = call.argument<Number>("maxAgeMillis")?.toLong() ?: 0
                            val record = key?.let { preferences.getString(it, null) }
                            val writtenAt = record?.substringBefore(':')?.toLongOrNull()
                            val age = writtenAt?.let { System.currentTimeMillis() - it }
                            val hit = if (record != null && key != null && age != null && age >= 0 && age < ageLimit) {
                                mapOf("ageMillis" to age, "value" to decode(record.substringAfter(':'), key))
                            } else null
                            result.success(hit)
                        }
                        "write" -> {
                            val value = call.argument<String>("value")?.encodeToByteArray()
                            if (key != null && value != null && value.size <= MAX_ENTRY_BYTES) {
                                val editor = preferences.edit()
                                val removed = preferences.all.entries
                                    .filter { it.key != key }
                                    .sortedBy { (it.value as? String)?.substringBefore(':')?.toLongOrNull() ?: 0 }
                                    .dropLast(MAX_ENTRIES - 1)
                                removed.forEach { editor.remove(it.key) }
                                editor.putString(key, "${System.currentTimeMillis()}:${encode(value, key)}")
                                editor.apply()
                            }
                            result.success(null)
                        }
                        "clear" -> {
                            val editor = preferences.edit()
                            preferences.all.keys.filter { it.startsWith(prefix) }.forEach { editor.remove(it) }
                            editor.apply()
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (_: Exception) {
                    if (key != null) preferences.edit().remove(key).apply()
                    result.success(null)
                }
            }
        }
}

private fun digest(value: String): String =
    Base64.encodeToString(
        MessageDigest.getInstance("SHA-256").digest(value.encodeToByteArray()),
        Base64.URL_SAFE or Base64.NO_WRAP,
    )

private fun encryptionKey(): SecretKey {
    val keys = KeyStore.getInstance(KEYSTORE).apply { load(null) }
    return keys.getKey(KEY_ALIAS, null) as? SecretKey ?: KeyGenerator
        .getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE)
        .apply {
            init(
                KeyGenParameterSpec.Builder(
                    KEY_ALIAS,
                    KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
                )
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .build(),
            )
        }
        .generateKey()
}

private fun encode(value: ByteArray, key: String): String {
    val cipher = Cipher.getInstance("AES/GCM/NoPadding").apply {
        init(Cipher.ENCRYPT_MODE, encryptionKey())
        updateAAD(key.encodeToByteArray())
    }
    return Base64.encodeToString(cipher.iv + cipher.doFinal(value), Base64.NO_WRAP)
}

private fun decode(value: String, key: String): String {
    val payload = Base64.decode(value, Base64.NO_WRAP)
    val cipher = Cipher.getInstance("AES/GCM/NoPadding").apply {
        init(Cipher.DECRYPT_MODE, encryptionKey(), GCMParameterSpec(128, payload.copyOfRange(0, IV_SIZE)))
        updateAAD(key.encodeToByteArray())
    }
    return cipher.doFinal(payload, IV_SIZE, payload.size - IV_SIZE).decodeToString()
}
