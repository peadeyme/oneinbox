package com.peadey.inzo_native;

import android.content.Context;
import android.content.SharedPreferences;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;

import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.util.Arrays;

import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

/** Small secrets, sealed with a key that lives in the phone's Keystore and never leaves it. */
final class InzoSafe {
  private static final String ALIAS = "inzo_safe_v1";

  private InzoSafe() {}

  private static SharedPreferences box(Context c) {
    return c.getSharedPreferences("inzo_safe", Context.MODE_PRIVATE);
  }

  private static synchronized SecretKey key() throws Exception {
    KeyStore ks = KeyStore.getInstance("AndroidKeyStore");
    ks.load(null);
    if (ks.containsAlias(ALIAS)) {
      java.security.Key k = ks.getKey(ALIAS, null);
      if (k instanceof SecretKey) return (SecretKey) k;
    }
    KeyGenerator g = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore");
    g.init(new KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
        .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
        .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
        .setKeySize(256)
        .build());
    return g.generateKey();
  }

  static void set(Context c, String name, String value) throws Exception {
    if (value == null) {
      box(c).edit().remove(name).commit();
      return;
    }
    Cipher x = Cipher.getInstance("AES/GCM/NoPadding");
    x.init(Cipher.ENCRYPT_MODE, key());
    byte[] iv = x.getIV();
    byte[] sealed = x.doFinal(value.getBytes(StandardCharsets.UTF_8));
    byte[] all = new byte[1 + iv.length + sealed.length];
    all[0] = (byte) iv.length;
    System.arraycopy(iv, 0, all, 1, iv.length);
    System.arraycopy(sealed, 0, all, 1 + iv.length, sealed.length);
    box(c).edit().putString(name, Base64.encodeToString(all, Base64.NO_WRAP)).commit();
  }

  static String get(Context c, String name) throws Exception {
    String v = box(c).getString(name, null);
    if (v == null) return null;
    byte[] all = Base64.decode(v, Base64.NO_WRAP);
    int n = all[0];
    Cipher x = Cipher.getInstance("AES/GCM/NoPadding");
    x.init(Cipher.DECRYPT_MODE, key(), new GCMParameterSpec(128, Arrays.copyOfRange(all, 1, 1 + n)));
    return new String(x.doFinal(Arrays.copyOfRange(all, 1 + n, all.length)), StandardCharsets.UTF_8);
  }
}
