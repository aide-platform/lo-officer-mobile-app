package com.it_nomads.fluttersecurestorage;

import android.content.Context;
import android.content.SharedPreferences;
import android.util.Log;

import androidx.security.crypto.EncryptedSharedPreferences;
import androidx.security.crypto.MasterKey;

import java.io.IOException;
import java.security.GeneralSecurityException;
import java.util.HashMap;
import java.util.Map;

/**
 * Changed for the LO app (see PATCHES.md): values are kept only in EncryptedSharedPreferences
 * (AES-256-GCM, key in the Android Keystore). The original also carried an AES-CBC / RSA-PKCS1 store
 * as a fallback; the LO app never selected it, and it is removed (CIRA/VAPT: CWE-649, CWE-327).
 */
public class FlutterSecureStorage {

    private static final String TAG = "SecureStorageAndroid";

    private final Context applicationContext;
    protected String ELEMENT_PREFERENCES_KEY_PREFIX = "VGhpcyBpcyB0aGUgcHJlZml4IGZvciBhIHNlY3VyZSBzdG9yYWdlCg";
    protected Map<String, Object> options;
    private String sharedPreferencesName = "FlutterSecureStorage";
    private SharedPreferences preferences;
    private String openName;

    public FlutterSecureStorage(Context context, Map<String, Object> options) {
        this.options = options;
        applicationContext = context.getApplicationContext();
    }

    boolean getResetOnError() {
        return "true".equals(options.get("resetOnError"));
    }

    public String addPrefixToKey(String key) {
        return ELEMENT_PREFERENCES_KEY_PREFIX + "_" + key;
    }

    public boolean containsKey(String key) throws Exception {
        return open().contains(key);
    }

    public String read(String key) throws Exception {
        return open().getString(key, null);
    }

    public Map<String, String> readAll() throws Exception {
        String prefix = ELEMENT_PREFERENCES_KEY_PREFIX + "_";
        Map<String, String> all = new HashMap<>();
        for (Map.Entry<String, ?> entry : open().getAll().entrySet()) {
            if (entry.getKey().startsWith(prefix) && entry.getValue() instanceof String) {
                all.put(entry.getKey().substring(prefix.length()), (String) entry.getValue());
            }
        }
        return all;
    }

    public void write(String key, String value) throws Exception {
        open().edit().putString(key, value).apply();
    }

    public void delete(String key) throws Exception {
        open().edit().remove(key).apply();
    }

    public void deleteAll() throws Exception {
        open().edit().clear().apply();
    }

    protected void ensureOptions() {
        Object name = options.get("sharedPreferencesName");
        if (name instanceof String && !((String) name).isEmpty()) {
            sharedPreferencesName = (String) name;
        }
        Object prefix = options.get("preferencesKeyPrefix");
        if (prefix instanceof String && !((String) prefix).isEmpty()) {
            ELEMENT_PREFERENCES_KEY_PREFIX = (String) prefix;
        }
    }

    private SharedPreferences open() throws GeneralSecurityException, IOException {
        ensureOptions();
        if (preferences != null && sharedPreferencesName.equals(openName)) {
            return preferences;
        }
        SharedPreferences opened;
        try {
            opened = create();
        } catch (GeneralSecurityException | IOException first) {
            // The stored key set no longer matches the Keystore key, so its values are unreadable for
            // good. Start empty (the officer signs in again) instead of using weaker storage.
            Log.e(TAG, "Encrypted storage unreadable, starting empty", first);
            applicationContext.deleteSharedPreferences(sharedPreferencesName);
            opened = create();
        }
        preferences = opened;
        openName = sharedPreferencesName;
        return opened;
    }

    private SharedPreferences create() throws GeneralSecurityException, IOException {
        MasterKey key = new MasterKey.Builder(applicationContext)
                .setKeyScheme(MasterKey.KeyScheme.AES256_GCM)
                .build();
        return EncryptedSharedPreferences.create(
                applicationContext,
                sharedPreferencesName,
                key,
                EncryptedSharedPreferences.PrefKeyEncryptionScheme.AES256_SIV,
                EncryptedSharedPreferences.PrefValueEncryptionScheme.AES256_GCM
        );
    }
}
