package com.familycardhouse.android;

import android.app.AlertDialog;
import android.app.PictureInPictureParams;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.content.res.Configuration;
import android.graphics.Bitmap;
import android.graphics.Insets;
import android.graphics.drawable.ColorDrawable;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.util.Rational;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.webkit.JavascriptInterface;
import android.webkit.PermissionRequest;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import androidx.activity.OnBackPressedCallback;
import com.getcapacitor.Bridge;
import com.getcapacitor.BridgeActivity;
import com.getcapacitor.BridgeWebChromeClient;
import com.getcapacitor.BridgeWebViewClient;
import java.io.ByteArrayInputStream;
import java.util.Collections;
import java.util.Locale;
import java.util.regex.Pattern;

/**
 * Family Card House Android Capacitor entry point.
 *
 * Configures persistent DOM/IndexedDB storage, inline WebRTC media playback without
 * forced user gestures, host-validated camera/microphone permissions via Capacitor's
 * BridgeWebChromeClient, in-app navigation for local/direct/managed house invitations,
 * appearance-matched system bars, Back protection during active calls, and
 * Picture-in-Picture strictly while a live family call is running.
 */
public class MainActivity extends BridgeActivity {
    private static final String RELAY_WORKERS_HOST = "fch-relay.derekbreden.workers.dev";
    private static final int LIGHT_ROOM_BAR_COLOR = 0xfff1ede4;
    private static final int LIGHT_FELT_BAR_COLOR = 0xff174231;
    private static final int DARK_FELT_BAR_COLOR = 0xff0b241a;
    private static final Pattern SEAT_FRAGMENT = Pattern.compile("^seat=[a-fA-F0-9]{32}$");
    private static final Pattern ADMIN_FRAGMENT = Pattern.compile("^admin=[a-fA-F0-9]{48}$");
    private static final Pattern RETURN_FRAGMENT = Pattern.compile("^return=[A-Za-z0-9_-]{4,128}$");
    private static final String PAGE_CHROME_OBSERVER_JS =
            "(function(){"
                    + "var report=function(){"
                    + "var b=document.body,r=document.documentElement;"
                    + "if(!b||!r)return;"
                    + "var isLightTheme=r.dataset.theme==='light';"
                    + "var inGame=b.classList.contains('in-game');"
                    + "var companion=b.classList.contains('companion');"
                    + "var light=!inGame&&!companion&&isLightTheme;"
                    + "var barMode=light?1:(inGame?(isLightTheme?2:3):0);"
                    + "var dock=document.getElementById('video-dock');"
                    + "var inCall=Boolean(dock&&!dock.classList.contains('hidden'));"
                    + "if(window.fchAndroidChrome){"
                    + "if(typeof window.fchAndroidChrome.updatePageChrome==='function'){"
                    + "window.fchAndroidChrome.updatePageChrome(light,barMode,inCall);"
                    + "}else{window.fchAndroidChrome.updatePageState(light,inCall);}"
                    + "}"
                    + "};"
                    + "report();"
                    + "if(!window.__fchChromeObs){"
                    + "window.__fchChromeObs=true;"
                    + "var obs=new MutationObserver(report);"
                    + "obs.observe(document.documentElement,{attributes:true,attributeFilter:['data-theme']});"
                    + "obs.observe(document.body,{attributes:true,attributeFilter:['class']});"
                    + "var dock=document.getElementById('video-dock');"
                    + "if(dock)obs.observe(dock,{attributes:true,attributeFilter:['class']});"
                    + "}"
                    + "})();";

    private volatile boolean lightSystemBars = false;
    private volatile int systemBarMode = 0;
    private volatile boolean liveCallActive = false;
    private volatile Uri activeHouseOrigin;
    private OnBackPressedCallback houseBack;
    private View systemBarContainer;
    private AlertDialog leaveCallDialog;

    @Override
    public void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        installHouseBackHandler();
        configureTableWebView();
        installSystemBarInsets();
    }

    @Override
    public void onDestroy() {
        if (leaveCallDialog != null && leaveCallDialog.isShowing()) {
            leaveCallDialog.dismiss();
            leaveCallDialog = null;
        }
        super.onDestroy();
    }

    private void installSystemBarInsets() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM && getBridge() != null) {
            WebView page = getBridge().getWebView();
            if (page != null && page.getParent() instanceof View container) {
                systemBarContainer = container;
                getWindow().setNavigationBarContrastEnforced(false);
                container.setOnApplyWindowInsetsListener((view, insets) -> {
                    int edges = WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout();
                    Insets bars = insets.getInsets(edges);
                    Insets ime = insets.getInsets(WindowInsets.Type.ime());
                    int bottomInset = Math.max(bars.bottom, ime.bottom);
                    boolean light = lightSystemBars;
                    int barColor = systemBarColorFor(systemBarMode);
                    view.setBackground(new ColorDrawable(barColor));
                    WindowInsetsController controller = getWindow().getInsetsController();
                    if (controller != null) {
                        int mask = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                                | WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
                        controller.setSystemBarsAppearance(light ? mask : 0, mask);
                    }
                    view.setPadding(bars.left, bars.top, bars.right, bottomInset);
                    return new WindowInsets.Builder(insets)
                            .setInsets(edges | WindowInsets.Type.ime(), Insets.NONE)
                            .build();
                });
                container.requestApplyInsets();
            }
        } else {
            applySystemBarAppearance();
        }
    }

    private int systemBarColorFor(int mode) {
        return switch (mode) {
            case 1 -> LIGHT_ROOM_BAR_COLOR;
            case 2 -> LIGHT_FELT_BAR_COLOR;
            case 3 -> DARK_FELT_BAR_COLOR;
            default -> getColor(R.color.ic_launcher_background);
        };
    }

    @SuppressWarnings("deprecation")
    private void applySystemBarAppearance() {
        boolean light = lightSystemBars;
        int barColor = systemBarColorFor(systemBarMode);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM) {
            if (systemBarContainer != null) {
                systemBarContainer.requestApplyInsets();
            }
            return;
        }
        getWindow().setStatusBarColor(barColor);
        getWindow().setNavigationBarColor(barColor);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            WindowInsetsController controller = getWindow().getInsetsController();
            if (controller != null) {
                int mask = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                        | WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
                controller.setSystemBarsAppearance(light ? mask : 0, mask);
            }
        }
    }

    private void updateAutoPip() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            try {
                PictureInPictureParams params = new PictureInPictureParams.Builder()
                        .setAspectRatio(new Rational(16, 9))
                        .setAutoEnterEnabled(liveCallActive)
                        .build();
                setPictureInPictureParams(params);
            } catch (IllegalStateException ignored) {
                // Device or policy does not allow Picture-in-Picture right now.
            }
        }
    }

    private void syncPageChrome(boolean light, int barMode, boolean inCall) {
        boolean onLiveHouse = isCurrentlyOnLiveHouse();
        boolean canStyleBars = onLiveHouse || isCurrentlyOnAppOrigin();
        boolean nextLight = canStyleBars && light;
        int nextBarMode = canStyleBars ? barMode : 0;
        boolean nextCall = onLiveHouse && inCall;
        boolean barsChanged = nextLight != lightSystemBars || nextBarMode != systemBarMode;
        boolean callChanged = nextCall != liveCallActive;
        lightSystemBars = nextLight;
        systemBarMode = nextBarMode;
        liveCallActive = nextCall;
        if (barsChanged) {
            applySystemBarAppearance();
        }
        if (callChanged) {
            updateAutoPip();
        }
    }

    private void installHouseBackHandler() {
        Bridge bridge = getBridge();
        if (bridge == null || bridge.getWebView() == null) return;
        WebView page = bridge.getWebView();
        // A live house serves its own page without the bundled Capacitor listener.
        // Ask only the visible page to handle Back. Navigation must not silently end a hand or call.
        houseBack = new OnBackPressedCallback(false) {
            @Override
            public void handleOnBackPressed() {
                if (leaveCallDialog != null && leaveCallDialog.isShowing()) {
                    return;
                }
                String url = page.getUrl();
                page.evaluateJavascript(
                        "(() => {"
                                + "if (window.fchTableBack?.() || document.querySelector('dialog[open], body.in-game')) return 'handled';"
                                + "const dock = document.getElementById('video-dock');"
                                + "if (dock && !dock.classList.contains('hidden')) return 'call';"
                                + "return 'leave';"
                                + "})()",
                        result -> {
                            if (!isEnabled() || url == null || !url.equals(page.getUrl())) return;
                            if ("\"call\"".equals(result)) {
                                promptLeaveActiveCall(page, url);
                                return;
                            }
                            if (!"\"leave\"".equals(result)) return;
                            navigateBackFromHouse(page);
                        });
            }
        };
        getOnBackPressedDispatcher().addCallback(this, houseBack);
    }

    private void onPageNavigationStarted(Bridge bridge, String url) {
        boolean liveHouse = isLiveHouseUrl(bridge, url);
        if (houseBack != null) {
            houseBack.setEnabled(liveHouse);
        }
        if (!liveHouse) {
            activeHouseOrigin = null;
            syncPageChrome(false, 0, false);
        } else {
            activeHouseOrigin = Uri.parse(url);
            liveCallActive = false;
            updateAutoPip();
        }
    }

    private void onPageNavigationFinished(Bridge bridge, WebView view, String url) {
        boolean liveHouse = isLiveHouseUrl(bridge, url);
        if (houseBack != null) {
            houseBack.setEnabled(liveHouse);
        }
        if (liveHouse) {
            activeHouseOrigin = Uri.parse(url);
            view.evaluateJavascript(PAGE_CHROME_OBSERVER_JS, null);
        } else {
            activeHouseOrigin = null;
            if (url != null && !url.isEmpty() && isAppOrigin(bridge, Uri.parse(url))) {
                view.evaluateJavascript(PAGE_CHROME_OBSERVER_JS, null);
            } else {
                syncPageChrome(false, 0, false);
            }
        }
    }

    private void navigateBackFromHouse(WebView page) {
        if (page.canGoBack()) {
            page.goBack();
        } else {
            moveTaskToBack(true);
        }
    }

    private void promptLeaveActiveCall(WebView page, String expectedUrl) {
        if (isFinishing() || isDestroyed()) {
            return;
        }
        if (leaveCallDialog != null && leaveCallDialog.isShowing()) {
            return;
        }
        leaveCallDialog = new AlertDialog.Builder(this)
                .setTitle("Leave the call?")
                .setMessage("Going back will end your family call.")
                .setNegativeButton("Stay", (dialog, which) -> dialog.dismiss())
                .setPositiveButton("Leave call", (dialog, which) -> {
                    dialog.dismiss();
                    if (expectedUrl.equals(page.getUrl())) {
                        liveCallActive = false;
                        updateAutoPip();
                        navigateBackFromHouse(page);
                    }
                })
                .setOnDismissListener(dialog -> leaveCallDialog = null)
                .show();
    }

    @Override
    public void onConfigurationChanged(Configuration config) {
        super.onConfigurationChanged(config);
        Bridge bridge = getBridge();
        if (bridge != null && bridge.getWebView() != null) {
            String currentUrl = bridge.getWebView().getUrl();
            if (isLiveHouseUrl(bridge, currentUrl)
                    || (currentUrl != null && !currentUrl.isEmpty() && isAppOrigin(bridge, Uri.parse(currentUrl)))) {
                bridge.getWebView().evaluateJavascript(PAGE_CHROME_OBSERVER_JS, null);
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM) {
            getWindow().getDecorView().requestApplyInsets();
        } else {
            applySystemBarAppearance();
        }
    }

    @Override
    protected void onUserLeaveHint() {
        super.onUserLeaveHint();
        if (!liveCallActive || !isCurrentlyOnLiveHouse()) {
            return;
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !isInPictureInPictureMode()) {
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
        Bridge bridge = getBridge();
        if (bridge == null) {
            return;
        }
        WebView webView = bridge.getWebView();
        if (webView == null) {
            return;
        }

        webView.setOverScrollMode(View.OVER_SCROLL_NEVER);

        WebSettings settings = webView.getSettings();
        settings.setDomStorageEnabled(true);
        settings.setDatabaseEnabled(true);
        settings.setMediaPlaybackRequiresUserGesture(false);
        settings.setCacheMode(WebSettings.LOAD_DEFAULT);
        settings.setAllowFileAccess(false);
        settings.setMixedContentMode(WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE);
        settings.setSupportZoom(false);
        settings.setBuiltInZoomControls(false);
        settings.setDisplayZoomControls(false);

        webView.addJavascriptInterface(new PageChromeBridge(), "fchAndroidChrome");

        webView.setWebChromeClient(new BridgeWebChromeClient(bridge) {
            private void forwardPermissionRequest(PermissionRequest request) {
                super.onPermissionRequest(request);
            }

            @Override
            public void onPermissionRequest(final PermissionRequest request) {
                runOnUiThread(() -> {
                    if (isTrustedMediaOrigin(request.getOrigin(), activeHouseOrigin)) {
                        forwardPermissionRequest(request);
                    } else {
                        request.deny();
                    }
                });
            }
        });

        bridge.setWebViewClient(new HouseWebViewClient(bridge));
    }

    private final class PageChromeBridge {
        @JavascriptInterface
        public void updatePageState(boolean light, boolean inCall) {
            runOnUiThread(() -> syncPageChrome(light, light ? 1 : 0, inCall));
        }

        @JavascriptInterface
        public void updatePageChrome(boolean light, int barMode, boolean inCall) {
            runOnUiThread(() -> syncPageChrome(light, barMode, inCall));
        }
    }

    private final class HouseWebViewClient extends BridgeWebViewClient {
        private final Bridge bridge;

        HouseWebViewClient(Bridge bridge) {
            super(bridge);
            this.bridge = bridge;
        }

        @Override
        public void onPageStarted(WebView view, String url, Bitmap favicon) {
            super.onPageStarted(view, url, favicon);
            onPageNavigationStarted(bridge, url);
        }

        @Override
        public void onPageFinished(WebView view, String url) {
            super.onPageFinished(view, url);
            onPageNavigationFinished(bridge, view, url);
        }

        @Override
        public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest request) {
            Uri url = request != null ? request.getUrl() : null;
            if (url != null
                    && "http".equalsIgnoreCase(url.getScheme())
                    && !isLoopbackOrLocalHost(url.getHost())) {
                return new WebResourceResponse(
                        "text/plain",
                        "utf-8",
                        403,
                        "Cleartext HTTP is only allowed on the local network",
                        Collections.emptyMap(),
                        new ByteArrayInputStream(new byte[0]));
            }
            return super.shouldInterceptRequest(view, request);
        }

        @Override
        public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
            Uri url = request != null ? request.getUrl() : null;
            if (url == null) {
                return false;
            }
            if (request.isForMainFrame()) {
                return handleMainFrameNavigation(view, request, url);
            }
            if ("http".equalsIgnoreCase(url.getScheme()) && !isLoopbackOrLocalHost(url.getHost())) {
                return true;
            }
            return super.shouldOverrideUrlLoading(view, request);
        }

        @Deprecated
        @Override
        public boolean shouldOverrideUrlLoading(WebView view, String rawUrl) {
            if (rawUrl == null) {
                return false;
            }
            Uri url = Uri.parse(rawUrl);
            Boolean decision = decideMainFrameNavigation(view, url);
            if (decision != null) {
                return decision;
            }
            return super.shouldOverrideUrlLoading(view, rawUrl);
        }

        private boolean handleMainFrameNavigation(WebView view, WebResourceRequest request, Uri url) {
            Boolean decision = decideMainFrameNavigation(view, url);
            if (decision != null) {
                return decision;
            }
            return super.shouldOverrideUrlLoading(view, request);
        }

        private Boolean decideMainFrameNavigation(WebView view, Uri url) {
            String scheme = url.getScheme() != null ? url.getScheme().toLowerCase(Locale.ROOT) : "";
            if ("data".equals(scheme) || "blob".equals(scheme) || "about".equals(scheme)) {
                return false;
            }
            if (isAppOrigin(bridge, url)) {
                return null;
            }
            if ("http".equals(scheme)) {
                // Keep local network / loopback house tables in-app; never load plain public HTTP in-app.
                return !isLoopbackOrLocalHost(url.getHost());
            }
            if (!"https".equals(scheme)) {
                return null;
            }
            String host = normalizeHost(url.getHost());
            if ("familycardhouse.com".equals(host) && !hasHousePathOrFragment(url)) {
                boolean sameActiveHouse = activeHouseOrigin != null
                        && isSameOrigin(activeHouseOrigin, url)
                        && !isExternalLegalOrMarketingPath(url);
                if (sameActiveHouse) {
                    return false;
                }
                openExternalUrl(url);
                return true;
            }
            if (isAllowedInAppHouseUrl(bridge, view.getUrl(), url)) {
                activeHouseOrigin = url;
                return false;
            }
            openExternalUrl(url);
            return true;
        }
    }

    private void openExternalUrl(Uri url) {
        try {
            startActivity(new Intent(Intent.ACTION_VIEW, url));
        } catch (ActivityNotFoundException ignored) {
            // No external browser available on this device.
        }
    }

    private boolean isCurrentlyOnLiveHouse() {
        Bridge bridge = getBridge();
        if (bridge == null || bridge.getWebView() == null) {
            return false;
        }
        return isLiveHouseUrl(bridge, bridge.getWebView().getUrl());
    }

    private boolean isCurrentlyOnAppOrigin() {
        Bridge bridge = getBridge();
        if (bridge == null || bridge.getWebView() == null) {
            return false;
        }
        String url = bridge.getWebView().getUrl();
        return url != null && !url.isEmpty() && isAppOrigin(bridge, Uri.parse(url));
    }

    private static boolean isLiveHouseUrl(Bridge bridge, String rawUrl) {
        if (rawUrl == null || rawUrl.isEmpty()) {
            return false;
        }
        Uri uri = Uri.parse(rawUrl);
        String scheme = uri.getScheme();
        if (!"https".equalsIgnoreCase(scheme) && !"http".equalsIgnoreCase(scheme)) {
            return false;
        }
        return !isAppOrigin(bridge, uri);
    }

    private static boolean isAppOrigin(Bridge bridge, Uri uri) {
        if (bridge == null || uri == null) {
            return false;
        }
        String appHost = bridge.getHost();
        return appHost != null && appHost.equalsIgnoreCase(uri.getHost());
    }

    private static boolean isTrustedMediaOrigin(Uri origin, Uri activeHouse) {
        if (origin == null) {
            return false;
        }
        String scheme = origin.getScheme() != null ? origin.getScheme().toLowerCase(Locale.ROOT) : "";
        String host = normalizeHost(origin.getHost());
        if (host.isEmpty()) {
            return false;
        }
        if ("http".equals(scheme)) {
            return isLoopbackOrLocalHost(host);
        }
        if (!"https".equals(scheme)) {
            return false;
        }
        if (isLoopbackOrLocalHost(host) || isFirstPartyHouseHost(host)) {
            return true;
        }
        return activeHouse != null
                && "https".equalsIgnoreCase(activeHouse.getScheme())
                && isSameOrigin(activeHouse, origin);
    }

    private static boolean isExternalLegalOrMarketingPath(Uri url) {
        String path = url.getPath();
        if (path != null && (path.startsWith("/-/")
                || "/terms".equals(path)
                || "/terms.html".equals(path)
                || "/privacy".equals(path))) {
            return true;
        }
        return "apps".equals(url.getFragment());
    }

    private static boolean isAllowedInAppHouseUrl(Bridge bridge, String currentUrl, Uri url) {
        String host = normalizeHost(url.getHost());
        if (host.isEmpty()) {
            return false;
        }
        if (isLoopbackOrLocalHost(host)) {
            return true;
        }
        if ("familycardhouse.com".equals(host)) {
            return hasHousePathOrFragment(url);
        }
        if (isFirstPartyHouseHost(host)) {
            return true;
        }
        if (isDirectIpLiteral(host)) {
            return true;
        }
        if (hasHousePathOrFragment(url)) {
            return true;
        }
        if (currentUrl != null && !currentUrl.isEmpty()) {
            Uri current = Uri.parse(currentUrl);
            if (!isAppOrigin(bridge, current) && isSameOrigin(current, url)) {
                return true;
            }
        }
        return false;
    }

    private static boolean isFirstPartyHouseHost(String host) {
        return "familycardhouse.com".equals(host)
                || hasSubdomainSuffix(host, ".familycardhouse.com")
                || RELAY_WORKERS_HOST.equals(host);
    }

    private static boolean hasHousePathOrFragment(Uri url) {
        String path = url.getPath();
        if (path != null) {
            if (path.equals("/join")
                    || path.startsWith("/join/")
                    || path.startsWith("/h/")
                    || path.startsWith("/v1/managed/")
                    || path.contains("/join/")) {
                return true;
            }
        }
        String fragment = url.getFragment();
        if (fragment != null) {
            String trimmed = fragment.trim();
            if (SEAT_FRAGMENT.matcher(trimmed).matches()
                    || ADMIN_FRAGMENT.matcher(trimmed).matches()
                    || RETURN_FRAGMENT.matcher(trimmed).matches()) {
                return true;
            }
        }
        return false;
    }

    private static boolean isSameOrigin(Uri a, Uri b) {
        if (a == null || b == null) {
            return false;
        }
        String schemeA = a.getScheme() != null ? a.getScheme().toLowerCase(Locale.ROOT) : "";
        String schemeB = b.getScheme() != null ? b.getScheme().toLowerCase(Locale.ROOT) : "";
        if (!schemeA.equals(schemeB) || (!"https".equals(schemeA) && !"http".equals(schemeA))) {
            return false;
        }
        String hostA = normalizeHost(a.getHost());
        String hostB = normalizeHost(b.getHost());
        if (hostA.isEmpty() || !hostA.equals(hostB)) {
            return false;
        }
        return effectivePort(a, schemeA) == effectivePort(b, schemeB);
    }

    private static int effectivePort(Uri uri, String scheme) {
        int port = uri.getPort();
        if (port > 0) {
            return port;
        }
        return "https".equals(scheme) ? 443 : 80;
    }

    private static String normalizeHost(String rawHost) {
        if (rawHost == null) {
            return "";
        }
        String host = rawHost.trim().toLowerCase(Locale.ROOT);
        if (host.startsWith("[") && host.endsWith("]") && host.length() > 2) {
            host = host.substring(1, host.length() - 1);
        }
        if (host.endsWith(".")) {
            host = host.substring(0, host.length() - 1);
        }
        return host;
    }

    private static boolean isLoopbackOrLocalHost(String rawHost) {
        String host = normalizeHost(rawHost);
        if (host.isEmpty()) {
            return false;
        }
        if ("localhost".equals(host)
                || "127.0.0.1".equals(host)
                || "10.0.2.2".equals(host)
                || "::1".equals(host)
                || "0:0:0:0:0:0:0:1".equals(host)) {
            return true;
        }
        if (hasSubdomainSuffix(host, ".local")
                || hasSubdomainSuffix(host, ".lan")
                || hasSubdomainSuffix(host, ".home.arpa")) {
            return true;
        }
        int[] octets = parseIpv4Octets(host);
        if (octets != null) {
            if ((octets[0] == 0 && octets[1] == 0 && octets[2] == 0 && octets[3] == 0)
                    || (octets[0] == 255 && octets[1] == 255 && octets[2] == 255 && octets[3] == 255)) {
                return false;
            }
            return octets[0] == 10
                    || (octets[0] == 192 && octets[1] == 168)
                    || (octets[0] == 172 && octets[1] >= 16 && octets[1] <= 31)
                    || (octets[0] == 169 && octets[1] == 254)
                    || (octets[0] == 100 && octets[1] >= 64 && octets[1] <= 127);
        }
        if (host.contains(":")) {
            int colon = host.indexOf(':');
            String first = colon > 0 ? host.substring(0, colon) : "";
            if (!first.isEmpty()) {
                try {
                    int value = Integer.parseInt(first, 16);
                    if ((value & 0xfe00) == 0xfc00 || (value & 0xffc0) == 0xfe80) {
                        return true;
                    }
                } catch (NumberFormatException ignored) {
                    return false;
                }
            }
        }
        return false;
    }

    private static boolean isDirectIpLiteral(String host) {
        int[] octets = parseIpv4Octets(host);
        if (octets != null) {
            return !((octets[0] == 0 && octets[1] == 0 && octets[2] == 0 && octets[3] == 0)
                    || (octets[0] == 255 && octets[1] == 255 && octets[2] == 255 && octets[3] == 255));
        }
        return host.contains(":") && !host.contains(" ");
    }

    private static int[] parseIpv4Octets(String host) {
        String[] parts = host.split("\\.", -1);
        if (parts.length != 4) {
            return null;
        }
        int[] octets = new int[4];
        for (int i = 0; i < 4; i++) {
            String part = parts[i];
            if (part.isEmpty() || part.length() > 3) {
                return null;
            }
            for (int j = 0; j < part.length(); j++) {
                char c = part.charAt(j);
                if (c < '0' || c > '9') {
                    return null;
                }
            }
            int value = Integer.parseInt(part);
            if (value < 0 || value > 255) {
                return null;
            }
            octets[i] = value;
        }
        return octets;
    }

    private static boolean hasSubdomainSuffix(String host, String suffix) {
        if (!host.endsWith(suffix)) {
            return false;
        }
        String prefix = host.substring(0, host.length() - suffix.length());
        return !prefix.isEmpty()
                && !prefix.startsWith(".")
                && !prefix.endsWith(".")
                && !prefix.contains("..");
    }
}
