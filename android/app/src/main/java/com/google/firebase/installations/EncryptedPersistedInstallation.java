package com.google.firebase.installations;

import android.content.Context;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.AtomicFile;

import com.google.firebase.FirebaseApp;
import com.google.firebase.installations.local.PersistedInstallation;
import com.google.firebase.installations.local.PersistedInstallationEntry;

import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;
import java.security.Key;
import java.security.KeyStore;
import java.util.Arrays;

import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

/**
 * Keeps the Firebase installation id and its tokens encrypted with an AES-256-GCM key from the Android Keystore
 * (CIRA audit 2.7). The key cannot be exported, so a copy of the app's files holds only ciphertext.
 * When the Keystore fails, the values stay in memory only. They are never written in plain text.
 */
class EncryptedPersistedInstallation extends PersistedInstallation {

    private static final String KEYSTORE = "AndroidKeyStore";
    private static final String KEY_ALIAS = "firebase_installation";
    private static final String TRANSFORMATION = "AES/GCM/NoPadding";
    private static final int IV_BYTES = 12;
    private static final int TAG_BITS = 128;

    private final AtomicFile file;
    private final byte[] appId;
    private PersistedInstallationEntry unsaved;

    EncryptedPersistedInstallation(FirebaseApp app) {
        super(app);
        Context context = app.getApplicationContext();
        file = new AtomicFile(new File(context.getNoBackupFilesDir(), "firebase_installation.enc"));
        appId = app.getPersistenceKey().getBytes(StandardCharsets.UTF_8);
        // An older version of the app wrote the tokens in plain text: take them over once, so push keeps working.
        PersistedInstallationEntry old = super.readPersistedInstallationEntryValue();
        if (old.getFirebaseInstallationId() != null && !file.getBaseFile().exists()) {
            insertOrUpdatePersistedInstallationEntry(old);
        }
        super.clearForTesting();
    }

    @Override
    public synchronized PersistedInstallationEntry readPersistedInstallationEntryValue() {
        if (unsaved != null) {
            return unsaved;
        }
        JSONObject json = new JSONObject();
        if (file.getBaseFile().exists()) {
            try {
                json = new JSONObject(new String(decrypt(file.readFully()), StandardCharsets.UTF_8));
            } catch (Exception e) {
                // Unreadable (Keystore key was reset): Firebase registers this installation again.
                file.delete();
            }
        }
        RegistrationStatus[] statuses = RegistrationStatus.values();
        int status = json.optInt("status", RegistrationStatus.ATTEMPT_MIGRATION.ordinal());
        return PersistedInstallationEntry.builder()
                .setFirebaseInstallationId(json.optString("fid", null))
                .setRegistrationStatus(status >= 0 && status < statuses.length ? statuses[status] : RegistrationStatus.ATTEMPT_MIGRATION)
                .setAuthToken(json.optString("auth", null))
                .setRefreshToken(json.optString("refresh", null))
                .setTokenCreationEpochInSecs(json.optLong("created", 0))
                .setExpiresInSecs(json.optLong("expires", 0))
                .setFisError(json.optString("error", null))
                .build();
    }

    @Override
    public synchronized PersistedInstallationEntry insertOrUpdatePersistedInstallationEntry(PersistedInstallationEntry entry) {
        FileOutputStream out = null;
        try {
            JSONObject json = new JSONObject();
            json.put("fid", entry.getFirebaseInstallationId());
            json.put("status", entry.getRegistrationStatus().ordinal());
            json.put("auth", entry.getAuthToken());
            json.put("refresh", entry.getRefreshToken());
            json.put("created", entry.getTokenCreationEpochInSecs());
            json.put("expires", entry.getExpiresInSecs());
            json.put("error", entry.getFisError());
            byte[] encrypted = encrypt(json.toString().getBytes(StandardCharsets.UTF_8));
            out = file.startWrite();
            out.write(encrypted);
            file.finishWrite(out);
            unsaved = null;
        } catch (Exception e) {
            if (out != null) {
                file.failWrite(out);
            }
            unsaved = entry;
        }
        return entry;
    }

    @Override
    public synchronized void clearDataFile() {
        unsaved = null;
        file.delete();
        super.clearDataFile();
    }

    @Override
    public synchronized void clearForTesting() {
        unsaved = null;
        file.delete();
        super.clearForTesting();
    }

    private byte[] encrypt(byte[] plain) throws Exception {
        Cipher cipher = Cipher.getInstance(TRANSFORMATION);
        cipher.init(Cipher.ENCRYPT_MODE, secretKey());
        cipher.updateAAD(appId);
        byte[] cipherText = cipher.doFinal(plain);
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        out.write(cipher.getIV());
        out.write(cipherText);
        return out.toByteArray();
    }

    private byte[] decrypt(byte[] stored) throws Exception {
        Cipher cipher = Cipher.getInstance(TRANSFORMATION);
        cipher.init(Cipher.DECRYPT_MODE, secretKey(), new GCMParameterSpec(TAG_BITS, stored, 0, IV_BYTES));
        cipher.updateAAD(appId);
        return cipher.doFinal(Arrays.copyOfRange(stored, IV_BYTES, stored.length));
    }

    private static synchronized SecretKey secretKey() throws Exception {
        KeyStore keyStore = KeyStore.getInstance(KEYSTORE);
        keyStore.load(null);
        Key existing = keyStore.getKey(KEY_ALIAS, null);
        if (existing instanceof SecretKey) {
            return (SecretKey) existing;
        }
        KeyGenerator generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE);
        generator.init(new KeyGenParameterSpec.Builder(KEY_ALIAS, KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build());
        return generator.generateKey();
    }
}
