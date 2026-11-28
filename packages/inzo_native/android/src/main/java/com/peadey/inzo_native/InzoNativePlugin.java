package com.peadey.inzo_native;

import android.app.Activity;
import android.app.PictureInPictureParams;
import android.content.Context;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;

import androidx.media3.common.MediaItem;
import androidx.media3.common.MimeTypes;
import androidx.media3.effect.Presentation;
import androidx.media3.transformer.Composition;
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
      default:
        result.notImplemented();
    }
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
        Transformer transformer = new Transformer.Builder(context)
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
        EditedMediaItem item = new EditedMediaItem.Builder(MediaItem.fromUri(Uri.fromFile(new File(path))))
            .setEffects(new Effects(Collections.emptyList(), Collections.singletonList(Presentation.createForHeight(h))))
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
}
