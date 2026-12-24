package com.peadey.inzo_native;

import android.app.Activity;
import android.app.PictureInPictureParams;
import android.content.Context;
import android.media.MediaRecorder;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;

import androidx.media3.common.MediaItem;
import androidx.media3.common.MimeTypes;
import androidx.media3.effect.Presentation;
import androidx.media3.transformer.Composition;
import androidx.media3.transformer.DefaultEncoderFactory;
import androidx.media3.transformer.VideoEncoderSettings;
import androidx.media3.transformer.EditedMediaItem;
import androidx.media3.transformer.Effects;
import androidx.media3.transformer.ExportException;
import androidx.media3.transformer.ExportResult;
import androidx.media3.transformer.Transformer;

import java.io.File;
import java.util.Collections;
import android.content.pm.PackageManager;
import android.os.Build;
import android.util.Rational;

import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/** Picture-in-picture for videos (the whole app shrinks into a floating window showing the video). */
public class InzoNativePlugin implements FlutterPlugin, MethodChannel.MethodCallHandler, ActivityAware {
  private MethodChannel channel;
  private Activity activity;
  private Context context;

  @Override
  public void onAttachedToEngine(FlutterPluginBinding binding) {
    context = binding.getApplicationContext();
    channel = new MethodChannel(binding.getBinaryMessenger(), "inzo/native");
    channel.setMethodCallHandler(this);
  }

  @Override
  public void onDetachedFromEngine(FlutterPluginBinding binding) {
    if (channel != null) channel.setMethodCallHandler(null);
    channel = null;
  }

  @Override
  public void onAttachedToActivity(ActivityPluginBinding binding) {
    activity = binding.getActivity();
  }

  @Override
  public void onDetachedFromActivityForConfigChanges() {
    activity = null;
  }

  @Override
  public void onReattachedToActivityForConfigChanges(ActivityPluginBinding binding) {
    activity = binding.getActivity();
  }

  @Override
  public void onDetachedFromActivity() {
    activity = null;
  }

  @Override
  public void onMethodCall(MethodCall call, MethodChannel.Result result) {
    switch (call.method) {
      case "pipSupported":
        result.success(supported());
        break;
      case "enterPip":
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && supported()) {
          Integer w = call.argument("w");
          Integer h = call.argument("h");
          int ww = (w == null || w <= 0) ? 16 : w;
          int hh = (h == null || h <= 0) ? 9 : h;
          double r = (double) ww / hh;
          // Android only accepts ratios between 1:2.39 and 2.39:1
          if (r > 2.3) {
            ww = 23;
            hh = 10;
          } else if (r < 1 / 2.3) {
            ww = 10;
            hh = 23;
          }
          try {
            PictureInPictureParams params = new PictureInPictureParams.Builder().setAspectRatio(new Rational(ww, hh)).build();
            result.success(activity.enterPictureInPictureMode(params));
          } catch (Exception e) {
            result.success(false);
          }
        } else {
          result.success(false);
        }
        break;
      case "inPip":
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N && activity != null) {
          result.success(activity.isInPictureInPictureMode());
        } else {
          result.success(false);
        }
        break;
      case "compressVideo":
        compress(call.argument("path"), call.argument("out"), call.argument("height"), result);
        break;
      case "videoFrames":
        frames(call.argument("path"), call.argument("dir"), call.argument("count"), result);
        break;
      case "capStart":
        result.success(capStart(call.argument("path")));
        break;
      case "capLevel":
        result.success(capLevel());
        break;
      case "capStop":
        capStop();
        result.success(true);
        break;
      case "secretSet":
        try {
          InzoSafe.set(context, call.argument("k"), call.argument("v"));
          result.success(true);
        } catch (Exception e) {
          result.error("safe", e.getClass().getSimpleName(), null);
        }
        break;
      case "secretGet":
        try {
          result.success(InzoSafe.get(context, call.argument("k")));
        } catch (Exception e) {
          result.error("safe", e.getClass().getSimpleName(), null);
        }
        break;
      case "updateWidget":
        InzoWidget.save(context, call.argument("sales"), call.argument("waiting"), call.argument("owed"), call.argument("title"), call.argument("l1"), call.argument("l2"), call.argument("l3"));
        result.success(true);
        break;
      default:
        result.notImplemented();
    }
  }

  /** A few still pictures of a video, spread over its length (for the caption writer). */
  private void frames(final String path, final String dir, final Integer count, final MethodChannel.Result result) {
    final Handler main = new Handler(Looper.getMainLooper());
    new Thread(() -> {
      final java.util.ArrayList<String> out = new java.util.ArrayList<>();
      android.media.MediaMetadataRetriever r = new android.media.MediaMetadataRetriever();
      try {
        r.setDataSource(path);
        String d = r.extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_DURATION);
        long ms = d == null ? 0 : Long.parseLong(d);
        int n = count == null ? 3 : count;
        for (int i = 0; i < n && ms > 0; i++) {
          android.graphics.Bitmap b = r.getFrameAtTime((long) (ms * 1000.0 * (i + 0.5) / n), android.media.MediaMetadataRetriever.OPTION_CLOSEST_SYNC);
          if (b == null) continue;
          float k = Math.min(1f, 900f / Math.max(b.getWidth(), b.getHeight()));
          android.graphics.Bitmap s = k < 1f ? android.graphics.Bitmap.createScaledBitmap(b, Math.round(b.getWidth() * k), Math.round(b.getHeight() * k), true) : b;
          File f = new File(dir, "frame_" + System.currentTimeMillis() + "_" + i + ".jpg");
          try (java.io.FileOutputStream o = new java.io.FileOutputStream(f)) {
            s.compress(android.graphics.Bitmap.CompressFormat.JPEG, 80, o);
          }
          out.add(f.getAbsolutePath());
        }
      } catch (Exception e) {
        // an odd file: no pictures
      } finally {
        try {
          r.release();
        } catch (Exception e) {
          // already gone
        }
      }
      main.post(() -> result.success(out));
    }).start();
  }

  /** A smaller copy of a video (H.264 + AAC, this height), made on the phone. Answers the new path, or null. */
  private void compress(String path, String out, Integer height, MethodChannel.Result result) {
    if (path == null || out == null || context == null) {
      result.success(null);
      return;
    }
    final int h = height == null ? 720 : height;
    new Handler(Looper.getMainLooper()).post(() -> {
      try {
        new File(out).delete();
        // about what Telegram sends: 720p ≈ 1.7 Mbps
        final int bitrate = h < 600 ? 900_000 : (h < 900 ? 1_700_000 : 3_500_000);
        Transformer transformer = new Transformer.Builder(context)
            .setEncoderFactory(new DefaultEncoderFactory.Builder(context)
                .setRequestedVideoEncoderSettings(new VideoEncoderSettings.Builder().setBitrate(bitrate).build())
                .setEnableFallback(true)
                .build())
            .setVideoMimeType(MimeTypes.VIDEO_H264)
            .setAudioMimeType(MimeTypes.AUDIO_AAC)
            .addListener(new Transformer.Listener() {
              @Override
              public void onCompleted(Composition composition, ExportResult exportResult) {
                result.success(out);
              }

              @Override
              public void onError(Composition composition, ExportResult exportResult, ExportException exportException) {
                result.success(null);
              }
            })
            .build();
        // the short side gets this size (a portrait 1080×1920 at 720 → 720×1280, like Telegram)
        int outH = h;
        try {
          android.media.MediaMetadataRetriever mr = new android.media.MediaMetadataRetriever();
          mr.setDataSource(path);
          int vw = Integer.parseInt(mr.extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH));
          int vh = Integer.parseInt(mr.extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT));
          String rot = mr.extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION);
          mr.release();
          if (rot != null && (rot.equals("90") || rot.equals("270"))) { int t = vw; vw = vh; vh = t; }
          if (vw > 0 && vh > vw) outH = Math.round((float) h * vh / vw / 2f) * 2;
          if (vh > 0 && outH > vh) outH = vh;
        } catch (Exception ignored) {}
        EditedMediaItem item = new EditedMediaItem.Builder(MediaItem.fromUri(Uri.fromFile(new File(path))))
            .setEffects(new Effects(Collections.emptyList(), Collections.singletonList(Presentation.createForHeight(outH))))
            .build();
        transformer.start(item, out);
      } catch (Exception e) {
        result.success(null);
      }
    });
  }

  private boolean supported() {
    return Build.VERSION.SDK_INT >= Build.VERSION_CODES.O
        && activity != null
        && activity.getPackageManager().hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE);
  }

  // ── the assistant's ears: a small voice recording that also says how loud it is ──

  private MediaRecorder cap;

  private boolean capStart(String path) {
    capStop();
    if (path == null || context == null) return false;
    try {
      MediaRecorder r = Build.VERSION.SDK_INT >= 31 ? new MediaRecorder(context) : new MediaRecorder();
      r.setAudioSource(MediaRecorder.AudioSource.VOICE_RECOGNITION);
      r.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4);
      r.setAudioEncoder(MediaRecorder.AudioEncoder.AAC);
      r.setAudioSamplingRate(16000);
      r.setAudioEncodingBitRate(32000);
      r.setAudioChannels(1);
      r.setOutputFile(path);
      r.prepare();
      r.start();
      cap = r;
      return true;
    } catch (Exception e) {
      cap = null;
      return false;
    }
  }

  /** Loudness since the last call, in dB (0 = loudest, -160 = silence / not recording). */
  private double capLevel() {
    if (cap == null) return -160;
    try {
      int a = cap.getMaxAmplitude();
      return a <= 0 ? -160 : 20 * Math.log10(a / 32767.0);
    } catch (Exception e) {
      return -160;
    }
  }

  private void capStop() {
    MediaRecorder r = cap;
    cap = null;
    if (r == null) return;
    try {
      r.stop();
    } catch (Exception ignored) {
    }
    try {
      r.release();
    } catch (Exception ignored) {
    }
  }
}
