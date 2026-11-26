package com.peadey.inzo_native;

import android.app.Activity;
import android.app.PictureInPictureParams;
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

  @Override
  public void onAttachedToEngine(FlutterPluginBinding binding) {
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
      default:
        result.notImplemented();
    }
  }

  private boolean supported() {
    return Build.VERSION.SDK_INT >= Build.VERSION_CODES.O
        && activity != null
        && activity.getPackageManager().hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE);
  }
}
