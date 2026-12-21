package com.familycardhouse.android;

import android.app.PictureInPictureParams;
import android.content.res.Configuration;
import android.graphics.Insets;
import android.graphics.drawable.ColorDrawable;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.LayerDrawable;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.util.Rational;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.webkit.PermissionRequest;
import android.webkit.WebChromeClient;
import android.webkit.WebSettings;
import android.webkit.WebView;
import androidx.activity.OnBackPressedCallback;
import com.getcapacitor.BridgeActivity;
import com.getcapacitor.WebViewListener;

/**
 * Family Card House Android Capacitor entry point.
 *
 * Configures persistent DOM/IndexedDB storage, inline WebRTC media playback without
 * forced user gestures, camera/microphone permission forwarding for the active house,
 * and Picture-in-Picture when the player leaves the app during a family call.
 */
public class MainActivity extends BridgeActivity {
    @Override
    public void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        configureTableWebView();
        installHouseBackHandler();
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM && getBridge() != null) {
            WebView page = getBridge().getWebView();
            if (page != null && page.getParent() instanceof View container) {
                getWindow().setNavigationBarContrastEnforced(false);
                container.setOnApplyWindowInsetsListener((view, insets) -> {
                    int edges = WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout();
                    Insets bars = insets.getInsets(edges);
                    // Three-button navigation can sit below the table or along either edge.
                    Insets nav = insets.getInsets(WindowInsets.Type.navigationBars());
                    boolean light = !getResources().getConfiguration().isNightModeActive();
                    int felt = getColor(R.color.ic_launcher_background);
                    LayerDrawable surround = new LayerDrawable(new Drawable[]{
                        new ColorDrawable(light ? 0xfffff7e6 : felt), new ColorDrawable(felt)
                    });
                    surround.setLayerInset(1, nav.left, nav.top, nav.right, nav.bottom);
                    view.setBackground(surround);
                    int flag = WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
                    getWindow().getInsetsController().setSystemBarsAppearance(light ? flag : 0, flag);
                    view.setPadding(bars.left, bars.top, bars.right, bars.bottom);
                    // The WebView still needs keyboard insets. Its CSS safe area excludes this padding.
                    return new WindowInsets.Builder(insets).setInsets(edges, Insets.NONE).build();
                });
                container.requestApplyInsets();
            }
        }
    }

    private void installHouseBackHandler() {
        if (getBridge() == null || getBridge().getWebView() == null) return;
        WebView page = getBridge().getWebView();
        // A live house serves its own page without the bundled Capacitor listener.
        // Ask only the visible page to handle Back. Navigation must not end a hand.
        OnBackPressedCallback houseBack = new OnBackPressedCallback(false) {
            @Override public void handleOnBackPressed() {
                String url = page.getUrl();
                page.evaluateJavascript(
                    "window.fchTableBack?.() || !!document.querySelector('dialog[open], body.in-game')",
                    handled -> {
                        if (!"false".equals(handled) || !isEnabled() || url == null || !url.equals(page.getUrl())) return;
                        if (page.canGoBack()) page.goBack();
                        else moveTaskToBack(true);
                    });
            }
        };
        getOnBackPressedDispatcher().addCallback(this, houseBack);
        getBridge().addWebViewListener(new WebViewListener() {
            @Override public void onPageLoaded(WebView view) {
                String url = view.getUrl();
                houseBack.setEnabled(url != null && !getBridge().getHost().equals(Uri.parse(url).getHost()));
            }
        });
    }

    @Override
    public void onConfigurationChanged(Configuration config) {
        super.onConfigurationChanged(config);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM) {
            getWindow().getDecorView().requestApplyInsets();
        }
    }

    @Override
    public void onStart() {
        super.onStart();
        configureTableWebView();
    }

    @Override
    protected void onUserLeaveHint() {
        super.onUserLeaveHint();
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try {
                PictureInPictureParams params = new PictureInPictureParams.Builder()
                        .setAspectRatio(new Rational(16, 9))
                        .build();
                enterPictureInPictureMode(params);
            } catch (IllegalStateException ignored) {
                // Device or policy does not allow Picture-in-Picture right now.
            }
        }
    }

    private void configureTableWebView() {
        if (getBridge() == null) {
            return;
        }
        WebView webView = getBridge().getWebView();
        if (webView == null) {
            return;
        }

        WebSettings settings = webView.getSettings();
        settings.setDomStorageEnabled(true);
        settings.setDatabaseEnabled(true);
        settings.setMediaPlaybackRequiresUserGesture(false);
        settings.setCacheMode(WebSettings.LOAD_DEFAULT);
        settings.setAllowFileAccess(false);
        settings.setMixedContentMode(WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE);

        webView.setWebChromeClient(new WebChromeClient() {
            @Override
            public void onPermissionRequest(final PermissionRequest request) {
                runOnUiThread(() -> {
                    String origin = request.getOrigin() != null ? request.getOrigin().toString() : "";
                    boolean trustedScheme = origin.startsWith("https://")
                            || origin.startsWith("http://localhost")
                            || origin.startsWith("http://127.0.0.1")
                            || origin.startsWith("http://10.0.2.2")
                            || origin.endsWith(".local");
                    if (trustedScheme) {
                        request.grant(request.getResources());
                    } else {
                        request.deny();
                    }
                });
            }
        });
    }
}
