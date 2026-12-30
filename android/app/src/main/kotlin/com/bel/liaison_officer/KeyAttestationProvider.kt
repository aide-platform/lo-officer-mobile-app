package com.bel.liaison_officer

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.cert.X509Certificate

/**
 * Produces an Android key-attestation certificate chain for the server to
 * verify (CIRA / VAPT root-detection finding; the auditors bypassed the
 * on-device checks with Frida).
 *
 * A fresh EC key is generated inside the AndroidKeyStore with the server's
 * challenge set as the attestation challenge. The chain the keystore returns is
 * signed by the device's secure hardware up to a Google root, and carries the
 * verified-boot state. A rooted phone running Frida cannot forge that chain:
 * the attestation key never leaves the TEE / StrongBox.
 */
object KeyAttestationProvider {

    private const val KEY_ALIAS = "lo_device_attestation"

    /**
     * Generates a hardware-backed key for [challenge] and returns its
     * attestation chain, leaf first, each certificate base64-encoded (DER).
     *
     * @throws Exception when the device cannot produce a hardware attestation
     *         (no secure hardware, or the keystore refused). The caller treats
     *         a failure as "not attested" and, in monitor mode, logs it.
     */
    fun attest(challenge: ByteArray): List<String> {
        val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        // A new key each time, so each attestation carries this challenge only.
        if (keyStore.containsAlias(KEY_ALIAS)) {
            keyStore.deleteEntry(KEY_ALIAS)
        }

        val spec = KeyGenParameterSpec.Builder(KEY_ALIAS, KeyProperties.PURPOSE_SIGN)
            .setDigests(KeyProperties.DIGEST_SHA256)
            .setAlgorithmParameterSpec(java.security.spec.ECGenParameterSpec("secp256r1"))
            .setAttestationChallenge(challenge)
            .build()

        val generator = KeyPairGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_EC,
            "AndroidKeyStore",
        )
        generator.initialize(spec)
        generator.generateKeyPair()

        val chain = keyStore.getCertificateChain(KEY_ALIAS)
            ?: throw IllegalStateException("No attestation chain produced")

        return chain.map { certificate ->
            Base64.encodeToString((certificate as X509Certificate).encoded, Base64.NO_WRAP)
        }.also {
            // The key has done its job; do not leave it in the keystore.
            keyStore.deleteEntry(KEY_ALIAS)
        }
    }
}
