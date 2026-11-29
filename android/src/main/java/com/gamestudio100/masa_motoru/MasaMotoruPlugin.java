package com.gamestudio100.masa_motoru;

import android.app.UiModeManager;
import android.content.Context;
import android.content.pm.PackageManager;
import android.content.res.Configuration;
import android.os.Build;


import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/**
 * AR masa (pilot) için cihaz denetimi: Android 7+, televizyon değil, Google
 * Play AR hizmetleri (com.google.ar.core) ve Chrome (WebXR) kurulu. AR'nin
 * kendisi Chrome'da çalışır; uygulamaya AR kitaplığı eklenmez.
 */
public class MasaMotoruPlugin implements FlutterPlugin, MethodChannel.MethodCallHandler {
    private MethodChannel channel;
    private Context context;

    @Override
    public void onAttachedToEngine(FlutterPluginBinding binding) {
        context = binding.getApplicationContext();
        channel = new MethodChannel(binding.getBinaryMessenger(), "masa_motoru/ar");
        channel.setMethodCallHandler(this);
    }

    @Override
    public void onDetachedFromEngine(FlutterPluginBinding binding) {
        channel.setMethodCallHandler(null);
        channel = null;
    }

    private boolean installed(String pkg) {
        try {
            context.getPackageManager().getPackageInfo(pkg, 0);
            return true;
        } catch (PackageManager.NameNotFoundException e) {
            return false;
        }
    }

    private boolean tv() {
        UiModeManager m = (UiModeManager) context.getSystemService(Context.UI_MODE_SERVICE);
        return m != null && m.getCurrentModeType() == Configuration.UI_MODE_TYPE_TELEVISION;
    }

    @Override
    public void onMethodCall(MethodCall call, MethodChannel.Result result) {
        if ("supported".equals(call.method)) {
            result.success(Build.VERSION.SDK_INT >= 24 && !tv() && installed("com.google.ar.core") && installed("com.android.chrome"));
        } else {
            result.notImplemented();
        }
    }
}
