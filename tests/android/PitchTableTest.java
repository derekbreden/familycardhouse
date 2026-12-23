package com.familycardhouse.android;

import static org.junit.Assert.*;

import android.app.Instrumentation;
import android.graphics.Bitmap;
import android.graphics.Insets;
import android.os.Bundle;
import android.os.SystemClock;
import android.view.InputDevice;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.View;
import android.view.WindowInsets;
import android.webkit.WebView;
import androidx.test.core.app.ActivityScenario;
import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;
import java.io.File;
import java.io.FileOutputStream;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Test;
import org.junit.runner.RunWith;

@RunWith(AndroidJUnit4.class)
public class PitchTableTest {
    private final Instrumentation device = InstrumentationRegistry.getInstrumentation();
    private WebView page;

    @Test public void playPitch() throws Exception {
        Bundle args = InstrumentationRegistry.getArguments();
        int players = Integer.parseInt(args.getString("players", "4"));
        String theme = JSONObject.quote(args.getString("theme", "light"));
        try (ActivityScenario<MainActivity> scenario = ActivityScenario.launch(MainActivity.class)) {
            scenario.onActivity(activity -> page = activity.getBridge().getWebView());
            try {
                waitFor("window.fchNative?.platform === 'android' && $('#open-play')?.onclick");
                capture("01-home");
                tap("#open-join");
                waitFor("document.body.dataset.view === 'join' && $('#invite').getBoundingClientRect().width > 0");
                capture("01-join");
                back("document.body.dataset.view === 'home'");
                tap("#open-join");
                waitFor("document.body.dataset.view === 'join'");
                // The emulator has no camera. Load the decoder from the actual Scan action.
                js("Object.defineProperty(navigator.mediaDevices, 'getUserMedia', "
                    + "{configurable:true, value:async () => {throw new DOMException('No camera','NotFoundError')}})");
                tap("#scan-invite");
                waitFor("typeof window.jsQR === 'function' && !$('#invite-scanner').open && $('#error').textContent");
                js("delete navigator.mediaDevices.getUserMedia");
                dismissInviteKeyboard();
                tap("#nav-back");
                waitFor("document.body.dataset.view === 'home'");
                tap("#open-play");
                waitFor("document.body.dataset.view === 'solo' && !$('#house-rules').disabled && !$('#settings').disabled");
                // A touch during the first paint of the illustrated picker can turn into a long press.
                waitForPaint();
                String initialTheme = js("document.documentElement.dataset.theme");
                tap("#settings");
                waitFor("$('#prefs-dialog[open] input[name=appearance]')");
                tap("#prefs-dialog input[name=appearance][value=" + args.getString("theme") + "]");
                waitFor("document.documentElement.dataset.appearance === " + theme
                    + " && document.documentElement.dataset.theme === " + theme);
                String flow = args.getString("flow", "classic");
                if (flow.equals("rolling") && "dark".equals(args.getString("theme"))) {
                    tap("#prefs-dialog input[name=handedness][value=left]");
                    tap("#prefs-dialog input[name=index_size][value=extra_large]");
                }
                back("!$('#prefs-dialog[open]') && document.body.dataset.view === 'solo'");
                capture("02-shelf");
                if (flow.equals("rolling")) {
                    playRollingGreen(theme);
                    return;
                }
                if (flow.equals("tiles")) {
                    playTiles(theme);
                    return;
                }
                if (flow.equals("exchange")) {
                    playExchange();
                    return;
                }
                tap("#house-rules");
                waitFor("$('#solo-rules[open] .sheet-link')?.innerText.includes('Pitch')");
                tap("#solo-rules .sheet-link");
                waitFor("$('.pitch-settings')?.dataset.mode === '13' && $('#pr-points').value === '52'");
                tap("input[name=seats][value='" + players + "']");
                capture("03-thirteen");
                tap("input[name=points_mode][value=ten]");
                waitFor("$('.pitch-settings').dataset.mode === '10'");
                capture("04-ten");
                tap("input[name=points_mode][value=three]");
                waitFor("$('.pitch-settings').dataset.mode === '4' && $('#pr-points').value === '11'"
                    + " && $('#pr-size').textContent === '52 cards' && $('#pr-two-title').textContent === 'Low trump'");
                capture("05-four");
                show(".pitch-settings .classic", "06-game");
                show(".pitch-settings .low", "07-low");
                tap(".pitch-settings summary.more");
                waitFor("$('.pitch-settings details').open && $('#pr-be').textContent === '9'"
                    + " && $('#pr-de').textContent === '12'");
                show(".pitch-settings .winning", "08-winning");
                tap("#rules-dialog .sheet-actions button.primary");
                waitFor("!$('#rules-dialog[open]') && $('#solo-rules .sheet-link').innerText.includes('4-point to 11')");
                capture("09-saved");
                tap("#solo-rules .sheet-head button");
                tap("#solo a[href$='game=pitch']");
                waitFor("$('#rule-summary')?.textContent.includes('4-point to 11')"
                    + " && document.documentElement.dataset.theme === " + theme
                    + " && $('.pitch-surface')?.dataset.count === '" + players + "'"
                    + " && count('.pc-held') === 6 && $('.bid-pass-btn')");
                checkHandCues(false);
                capture("10-auction");
                checkTableBounds();
                checkTableMenu();
                tap(".bid-pass-btn");
                waitFor("$('.pitch-surface[data-phase=play], .bid-pass-btn:enabled, .bid-btn:enabled')");
                // After an all-pass redeal, guarantee a bidder even if every opponent passes again.
                if ("true".equals(js("!!$('.bid-btn:enabled')"))) {
                    tap(".bid-btn[aria-label='Bid 4']");
                    tap(".pc-suit");
                    tap(".pc-commit");
                    if (players == 5) {
                        tap(".pc-rank");
                        tap(".pc-commit");
                    }
                } else if ("true".equals(js("!!$('.bid-pass-btn:enabled')"))) {
                    tap(".bid-pass-btn");
                }
                for (int cards = 6; cards > 0; cards--) {
                    waitFor("$('.pitch-surface[data-phase=play]:not(.pc-holding) .pc-held:enabled')"
                        + " && count('.pc-held') === " + cards);
                    checkHandCues(true);
                    if (cards == 6) capture("11-play");
                    tap(".pc-held:enabled");
                    waitFor("$('.pc-held.chosen')");
                    checkHandCues(true);
                    if (cards == 6) {
                        capture("12-selected");
                        String selected = js("$('.pc-held.chosen').dataset.card");
                        String hand = js("[...document.querySelectorAll('.pc-held')].map(b => b.dataset.card)");
                        tap("#menu");
                        waitFor("$('#pause[open]')");
                        back("!$('dialog[open]')");
                        assertEquals("Keep the primed card", selected, js("$('.pc-held.chosen')?.dataset.card"));
                        back("!$('.pc-held.chosen') && !$('dialog[open]')");
                        back("$('#pause[open]')");
                        back("!$('dialog[open]')");
                        assertEquals("Back must not play a card", hand,
                            js("[...document.querySelectorAll('.pc-held')].map(b => b.dataset.card)"));
                        tap(".pc-held:enabled");
                        waitFor("$('.pc-held.chosen')");
                        assertEquals(selected, js("$('.pc-held.chosen').dataset.card"));
                    }
                    tap(".pc-held.chosen");
                    waitFor("count('.pc-held') < " + cards);
                }
                // The score surface mounts before the point cards land. Capture the completed count.
                waitFor("$('.pitch-surface[data-phase=score]:not(.pc-holding) .pitch-next-hand-btn')"
                    + " && $('.pitch-felt-summary') && $('.pc-medallion .pc-m-v-status')"
                    + " && !$('#table-feedback').textContent");
                capture("13-score");
                tap("#menu");
                waitFor("$('#pause[open] #game-actions button')?.textContent.includes('Points and tricks')");
                tap("#pause[open] #game-actions button");
                waitFor("$('.pt-book[open]') && count('.pt-pages button') === 6"
                    + " && count('.pt-award') === 4 && $('.pt-tally').textContent.includes('Game')");
                capture("14-review");
                backToMenu();
                back("!$('dialog[open]') && $('.pitch-next-hand-btn')");
                assertEquals("A fresh install should match the device", theme, initialTheme);
            } catch (Exception | AssertionError failure) {
                try {
                    capture("failure");
                } catch (Exception | AssertionError screenshotError) {
                    failure.addSuppressed(screenshotError);
                }
                throw failure;
            }
        }
    }

    private void playRollingGreen(String theme) throws Exception {
        tap("#solo a[href$='game=rolling_green']");
        waitFor("document.documentElement.dataset.theme === " + theme
            + " && $('.rg-press')?.textContent.includes('Deal')");
        tap(".rg-press");
        String mine = ".rg-card[data-zone=mine]";
        String drawn = mine + "[aria-label$='just drawn']";
        waitFor("count('" + mine + ":enabled') === 3 && $('.rg-card[data-zone=top]:enabled')");
        capture("03-dealt");
        String pile = "getComputedStyle($('.rg-card[data-zone=top] i + i')).backgroundImage";
        String held = "getComputedStyle($(\"" + drawn + " i + i\")).backgroundImage";
        String face = js(pile);
        assertTrue(face.contains("image/svg+xml"));
        tap(".rg-card[data-zone=top]");
        waitFor("$('.rg-press')?.getAttribute('aria-label')?.startsWith('Take ')");
        tap(".rg-press");
        waitFor("count('" + mine + ":enabled') === 4 && $(\"" + drawn + "\")");
        assertEquals("Taking the card changed its print", face, js(held));
        capture("04-drawn");
        waitFor("(() => { const d = $(\"" + drawn + "\"), b = d.getBoundingClientRect();"
            + " return [...document.querySelectorAll('" + mine + "')].every(e => e === d || ("
            + theme + " === 'dark' ? e.getBoundingClientRect().left > b.right"
            + " : e.getBoundingClientRect().right < b.left)); })()");
        tap(mine + ":not([aria-label$='just drawn'])");
        waitFor("$('.rg-press')?.getAttribute('aria-label')?.startsWith('Discard ')");
        tap(drawn);
        waitFor("$(\"" + drawn + "\").getAttribute('aria-pressed') === 'true' && count('" + mine + "[aria-pressed=true]') === 1");
        assertEquals("Selecting the card changed its print", face, js(held));
        capture("05-chosen");
        waitFor("(() => { const b = $('.rg-press').getBoundingClientRect();"
            + " return [...document.querySelectorAll('" + mine + "')].every(e => e.getBoundingClientRect().top > b.bottom); })()");
        tap(drawn);
        waitFor("count('" + mine + "') === 3 && !$(\"" + drawn + "\")");
        assertEquals("Discarding the card changed its print", face, js(pile));
        capture("06-discarded");
    }

    private void playTiles(String theme) throws Exception {
        tap("#solo a[href$='game=tiles']");
        waitFor("document.documentElement.dataset.theme === " + theme
            + " && count('.tiles-scores button.tiles-score') === 2 && count('.tile-piece:enabled') === 7");
        checkTableBounds();
        waitFor("count('.tiles-slot') === 7 && count('.tiles-cell') === 225"
            + " && count('.tiles-place .fch-seat-video-inner') === 2"
            + " && $('.tile-rack').getBoundingClientRect().top > $('.tiles-board-wrap').getBoundingClientRect().bottom"
            + " && $('.tiles-bag').getBoundingClientRect().left > $('.tile-rack').getBoundingClientRect().right");
        checkTilesTurn("You");
        capture("03-rack");
        for (int turn = 0; turn < 2; turn++) {
            tap("#menu");
            tap("#game-actions button[data-menu-icon=pass]");
            tap("#confirm-choice button.primary");
            checkTilesTurn("Grandpa");
            if (turn == 1) {
                // The computer replies before the usual screenshot delay.
                waitFor("!$('.tiles-turn:not([hidden])').getAnimations().length");
                waitForPaint();
                saveFrame("04-waiting");
            }
            checkTilesTurn("You");
        }
        capture("05-reply");
        tap(".tiles-score:not(.is-self)");
        waitFor("count('.paper-pad-backdrop[open] .paper-col-name') === 2");
        capture("06-sheet");
        back("!$('dialog[open]') && count('.tile-piece:enabled') === 7");
        checkTilesTurn("You");
    }

    private void checkTilesTurn(String seat) throws Exception {
        waitFor("(() => { const active = $('.tiles-score[aria-current=true][data-seat=" + seat + "]'),"
            + " waiting = $('.tiles-score:not([aria-current=true])');"
            + " const [arrow, extra] = [...document.querySelectorAll('.tiles-turn')].filter(el => el.getClientRects().length);"
            + " if (!waiting || !arrow || extra || !active?.contains(arrow)) return false;"
            + " const inks = el => [getComputedStyle(el.closest('.tiles-place')).borderBottomColor,"
            + " getComputedStyle(el.closest('.tiles-place').querySelector('.fch-seat-name')).color,"
            + " getComputedStyle(el.querySelector('.tiles-score-total')).color];"
            + " const brightness = css => { const [r,g,b,a=1] = css.match(/[0-9.]+/g).map(Number); return a*(r+g+b); };"
            + " const dim = inks(waiting);"
            + " return getComputedStyle(arrow.querySelector('path')).fill === 'rgb(255, 209, 129)'"
            + " && dim.every(color => color === dim[0])"
            + " && inks(active).every(color => brightness(color) > brightness(dim[0])); })()");
    }

    private void checkHandCues(boolean choosing) throws Exception {
        waitFor("$('.pc-hand') && getComputedStyle($('.pc-hand'),'::before').content === 'none'"
            + " && !!$('.pc-hand:not([inert]) .pc-held:enabled') === " + choosing
            + " && [...document.querySelectorAll('.pc-held')].every(b => {"
            + " const paper = b.querySelector('.pc-paper'), ready = !b.disabled && !b.closest('[inert]');"
            + " const edge = getComputedStyle(paper,'::before').content !== 'none';"
            + " const burn = b.classList.contains('pc-burning');"
            + " const dashed = getComputedStyle(paper,'::after').borderTopStyle === 'dashed';"
            + " const brightness = burn ? 0.72 : ready ? 1.028 : 0.855;"
            + " const tab = getComputedStyle(b.querySelector('.pc-play')).display !== 'none';"
            + " const selected = b.classList.contains('chosen');"
            + " return edge === (ready && !selected) && tab === (ready && selected)"
            + " && dashed === burn && (!burn || (b.disabled && !selected))"
            + " && getComputedStyle(paper).filter.includes('brightness(' + brightness + ')'); })");
    }

    private void playExchange() throws Exception {
        tap("#solo a[href$='game=pitch']");
        waitFor("$('.pitch-surface[data-count=\"5\"]') && count('.pc-held') === 9 && $('.bid-btn')");
        checkTableBounds();
        checkHandCues(false);
        capture("03-bid");
        tap(".bid-btn[aria-label='Bid 13']");
        waitFor("count('.pc-suit') === 4");
        // Pick the longest dealt suit so a fresh shuffle always gives the bidder a lead.
        String suit = js("(() => { const names = [...document.querySelectorAll('.pc-held')].map(b=>b.getAttribute('aria-label'));"
            + " const counts = ['clubs','diamonds','hearts','spades'].map(s=>names.filter(n=>n.endsWith(s)).length);"
            + " return 1+counts.indexOf(Math.max(...counts)); })()");
        tap(".pc-suit:nth-child(" + suit + ")");
        tap(".pc-commit");
        tap(".pc-rank");
        checkHandCues(false);
        capture("04-call");
        tap(".pc-commit");
        waitFor("$('.pc-stock .back') && $('.pc-hand[inert]') && !$('.pc-held:enabled')");
        checkHandCues(false);
        capture("05-kitty");
        waitFor("$('.pc-held:enabled') && !$('.pc-hand[inert]') && !$('.pc-flight')");
        checkHandCues(true);
        capture("06-ready");
        int held = Integer.parseInt(js("count('.pc-held')"));
        assertTrue("Keep off-suits to fill a short hand", held >= 6);
        int extras = held - 6;
        assertEquals("The local seat mirrors the whole hand", held, Integer.parseInt(js("count('.pc-home .back')")));
        assertEquals("No labels or second suits on the paper", "0", js("count('.pc-drawn,.pc-burn,.pc-off')"));
        assertEquals("Burns are disabled before selection", extras, Integer.parseInt(js("count('.pc-burning:disabled')")));
        String burns = js("[...document.querySelectorAll('.pc-burning')].map(b=>b.dataset.card)");
        tap(".pc-held:enabled");
        waitFor("$('.pc-held.chosen')");
        checkHandCues(true);
        assertEquals("Selecting keeps the hand intact", held, Integer.parseInt(js("count('.pc-held')")));
        assertEquals("Only the extra cards are set aside", extras, Integer.parseInt(js("count('.pc-burning')")));
        capture("07-choice");
        String chosen = js("$('.pc-held.chosen').dataset.card");
        if ("true".equals(js("!!$('.pc-held:enabled:not(.chosen)')"))) {
            tap(".pc-held:enabled:not(.chosen)");
            waitFor("$('.pc-held.chosen')?.dataset.card !== " + chosen);
            chosen = js("$('.pc-held.chosen').dataset.card");
            assertEquals("Switching keeps the hand intact", held, Integer.parseInt(js("count('.pc-held')")));
            assertEquals(extras, Integer.parseInt(js("count('.pc-burning')")));
            capture("08-changed");
        }
        assertEquals("The same cards stay set aside", burns, js("[...document.querySelectorAll('.pc-burning')].map(b=>b.dataset.card)"));
        tap(".pc-held.chosen");
        waitFor("$('.pt-spot') && count('.pc-held') === 5");
        assertEquals("The chosen card leads", chosen, js("$('.pt-spot').dataset.card"));
        assertEquals("No burn stays in hand", "true", js("[...document.querySelectorAll('.pc-held')]"
            + ".every(b=>!" + burns + ".includes(b.dataset.card))"));
        waitFor("!$('.pc-landing')");
        assertEquals("Each burn is face up under the play", extras, Integer.parseInt(js("count('.pt-spot:first-child .pc-under')")));
        assertEquals("The matching faces travel under the lead", "true", js("[...document.querySelectorAll('.pt-spot:first-child .pc-under')]"
            + ".every(b=>" + burns + ".includes(b.dataset.card))"));
        capture("09-lead");
    }

    private void dismissInviteKeyboard() throws Exception {
        long deadline = SystemClock.uptimeMillis() + 5000;
        boolean[] showing = new boolean[1];
        boolean dismissed = false;
        while (SystemClock.uptimeMillis() < deadline) {
            device.runOnMainSync(() -> showing[0] = page.getRootWindowInsets().isVisible(WindowInsets.Type.ime()));
            if (showing[0] && !dismissed) {
                device.sendKeyDownUpSync(KeyEvent.KEYCODE_BACK);
                dismissed = true;
            } else if (!showing[0] && dismissed) {
                break;
            }
            SystemClock.sleep(100);
        }
        assertFalse("Keyboard still covers the invitation", showing[0]);
        waitForPaint();
    }

    private void back(String expected) throws Exception {
        device.sendKeyDownUpSync(KeyEvent.KEYCODE_BACK);
        waitFor(expected);
    }

    private void backToMenu() throws Exception {
        back("$('#pause[open]') && count('dialog[open]') === 1");
    }

    private void checkTableMenu() throws Exception {
        String hand = "Array.from(document.querySelectorAll('.pc-held'), card => card.dataset.card)";
        String dealt = js(hand);
        back("$('#pause[open]')");
        capture("10-menu");
        tap("#score");
        waitFor("$('.paper-pad-backdrop[open]')");
        backToMenu();
        tap("#settings-btn");
        waitFor("$('#prefs-dialog[open]')");
        backToMenu();
        tap("#rules");
        waitFor("$('#rules-dialog[open]')");
        backToMenu();
        assertEquals("Only the current game belongs in the menu", "0", js("count('#new, #choose-game, #replay:not([hidden])')"));
        tap("#menu-exit");
        waitFor("$('#confirm-choice[open]')");
        capture("10-end-confirmation");
        backToMenu();
        back("!$('dialog[open]') && $('.bid-pass-btn')");
        assertEquals("Back must not redeal or leave the game", dealt, js(hand));
    }

    private void checkTableBounds() {
        int[] bounds = new int[4];
        device.runOnMainSync(() -> {
            Insets bars = page.getRootWindowInsets().getInsets(
                WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
            View window = page.getRootView();
            int[] origin = new int[2];
            page.getLocationInWindow(origin);
            bounds[0] = origin[0] - bars.left;
            bounds[1] = origin[1] - bars.top;
            bounds[2] = window.getWidth() - origin[0] - page.getWidth() - bars.right;
            bounds[3] = window.getHeight() - origin[1] - page.getHeight() - bars.bottom;
        });
        assertArrayEquals("Apply each visible system inset once", new int[4], bounds);
    }

    private String js(String expression) throws Exception {
        CompletableFuture<String> value = new CompletableFuture<>();
        String script = "(() => { const $ = s => document.querySelector(s),"
            + " count = s => document.querySelectorAll(s).length; return (" + expression + "); })()";
        device.runOnMainSync(() -> page.evaluateJavascript(script, value::complete));
        return value.get(25, TimeUnit.SECONDS);
    }

    private void waitFor(String expression) throws Exception {
        long limit = SystemClock.uptimeMillis() + 35_000;
        while (SystemClock.uptimeMillis() < limit) {
            try {
                if ("true".equals(js("Boolean(" + expression + ")"))) return;
            } catch (java.util.concurrent.TimeoutException lostReply) {
                // A page navigation can drop an in-flight WebView callback. Only repeat a read.
                if (SystemClock.uptimeMillis() >= limit) throw lostReply;
            }
            SystemClock.sleep(160);
        }
        fail("Timed out waiting for " + expression + "\n" + js("({theme:document.documentElement.dataset.theme,"
            + " view:document.body?.dataset.view, text:document.body?.innerText.slice(0, 1500)})"));
    }

    private void show(String selector, String name) throws Exception {
        js("$(" + JSONObject.quote(selector) + ").scrollIntoView({block:'center',behavior:'instant'})");
        capture(name);
    }

    // Use the WebView for locating controls. All moves enter via Android touchscreen events.
    private void tap(String selector) throws Exception {
        String query = "$(" + JSONObject.quote(selector) + ")";
        waitFor(query + " && !" + query + ".disabled && !" + query + ".closest('[inert], [data-pending=true]')");
        String target = "(" + query + ".closest('label') || " + query + ")";
        js(target + ".scrollIntoView({block:'nearest',behavior:'instant'})");
        waitForPaint();
        // A raised card can cover its neighbor entirely. Pick a reachable matching card.
        String hitTest = "(() => {for(const el of document.querySelectorAll(" + JSONObject.quote(selector) + ")){"
            + "if(el.disabled || el.closest('[inert], [data-pending=true]')) continue;"
            + "const e=el.closest('label') || el, b=e.getBoundingClientRect();"
            + "for (const dx of [.5,.2,.8,.08,.92]) for (const dy of [.5,.2,.8]) {"
            + "const x=b.left+b.width*dx,y=b.top+b.height*dy;"
            + "if (e.contains(document.elementFromPoint(x,y))) return [x*devicePixelRatio,y*devicePixelRatio];"
            + "}} return null;})()";
        long deadline = SystemClock.uptimeMillis() + 5000;
        String point = js(hitTest);
        while ("null".equals(point) && SystemClock.uptimeMillis() < deadline) {
            SystemClock.sleep(100);
            point = js(hitTest);
        }
        assertNotEquals("No visible tap target for " + selector, "null", point);
        JSONArray xy = new JSONArray(point);
        int[] origin = new int[2];
        device.runOnMainSync(() -> page.getLocationOnScreen(origin));
        float x = origin[0] + (float) xy.getDouble(0), y = origin[1] + (float) xy.getDouble(1);
        long down = SystemClock.uptimeMillis();
        for (int action : new int[]{MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP}) {
            MotionEvent event = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action, x, y, 0);
            event.setSource(InputDevice.SOURCE_TOUCHSCREEN);
            device.sendPointerSync(event);
            event.recycle();
            SystemClock.sleep(80);
        }
    }

    private void waitForPaint() throws Exception {
        CompletableFuture<Void> ready = new CompletableFuture<>();
        device.runOnMainSync(() -> page.postVisualStateCallback(0, new WebView.VisualStateCallback() {
            @Override public void onComplete(long requestId) {
                page.invalidate();
                page.postOnAnimation(() -> page.postOnAnimation(() -> ready.complete(null)));
            }
        }));
        ready.get(15, TimeUnit.SECONDS);
    }

    private void capture(String name) throws Exception {
        if (!name.equals("failure")) {
            // A DOM change can precede its visible frame by several hundred ms on a software GPU.
            SystemClock.sleep(450);
            waitForPaint();
            SystemClock.sleep(600);
        }
        saveFrame(name);
    }

    private void saveFrame(String name) throws Exception {
        File dir = new File(device.getTargetContext().getFilesDir(), "pitch");
        assertTrue(dir.isDirectory() || dir.mkdirs());
        Bitmap frame = device.getUiAutomation().takeScreenshot();
        assertNotNull(frame);
        try (FileOutputStream file = new FileOutputStream(new File(dir, name + ".png"))) {
            assertTrue(frame.compress(Bitmap.CompressFormat.PNG, 100, file));
        } finally {
            frame.recycle();
        }
    }
}
