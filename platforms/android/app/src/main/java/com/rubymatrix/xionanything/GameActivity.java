package com.rubymatrix.xionanything;

import android.Manifest;
import android.app.Presentation;
import android.content.Context;
import android.hardware.display.DisplayManager;
import android.view.Display;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.provider.Settings;
import android.widget.Toast;
import android.content.SharedPreferences;
import android.graphics.Bitmap;
import android.graphics.BlurMaskFilter;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Insets;
import android.graphics.LightingColorFilter;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.Rect;
import android.graphics.RectF;
import android.graphics.Shader;
import android.graphics.Typeface;
import android.os.Bundle;
import android.view.InputDevice;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowInsets;
import android.view.WindowManager;

import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;
import android.util.Log;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileOutputStream;
import java.io.FileReader;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.util.ArrayList;
import java.util.Arrays;

import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

import org.libsdl.app.SDLActivity;
import org.libsdl.app.SDLControllerManager;
import org.libsdl.app.SDLSurface;

/* The app's activity: SDL runs libmain.so (platforms/android/android_main.c) with the arguments from
 * getArguments(). Over the game's surface, Overlay draws the touch controls host/touch.c lays out
 * (through platforms/android/android_overlay.c) and the wallpaper beside the game; touches go through it to SDL.
 * The intent's gfx_test extra runs the offscreen graphics fixture instead of the game. */
public final class GameActivity extends SDLActivity {
    private Overlay overlay;
    private PadScreen padScreen;

    // platforms/android/android_overlay.c: the second screen's size (0, 0: none), and a finger on it
    // (action 0 down, 1 move, 2 up, 3 cancelled; x, y in its pixels)
    static native void nativePadScreen(int w, int h);
    static native void nativePadFinger(int action, long id, float x, float y);
    // a Kraken UI mode picked (0 Touch, 1 Touch Controller, 2 Game), or -1: open the menu
    static native void nativeUiMode(int mode);
    // the sign-in's number pad: 0-9 a digit, 10 Backspace, 11 Enter; 12 the game's chat line and keyboard
    static native void nativeSigninKey(int key);

    // the navigation bar's height, bar hidden or not: the picture ends above it (display_fit.c)
    static native void nativeFootInset(int px);

    // the Kraken sheet: 0 the Trusts view on or off, 1-4 a quick action (the utility addon's slot)
    static native void nativeKraken(int what);
    static native String nativeUtilLabel(int slot);
    static native boolean nativeTrustsOn();

    // android_overlay.c (signin.c): the one-time code has the focus, so the second screen shows a number pad
    public void setSigninKeypad(boolean on) {
        PadScreen p = padScreen;
        if (p != null)
            p.view.setKeypad(on);
    }

    // android_overlay.c (touch_mode_menu): the Kraken UI menu, on the second screen when there is one
    public void showModeMenu(final int cur) {
        runOnUiThread(new Runnable() { @Override public void run() {
            PadScreen p = padScreen;
            Context c = p != null ? p.getContext() : GameActivity.this;
            // with the second screen: the game's own view on top always, so Full UI is not offered
            final boolean two = p != null;
            String[] modes = two ? new String[] {"Bands on the lower screen", "Game only (no bands)"}
                    : new String[] {"Touch (Full UI)", "Touch Controller (bands)", "Game (no Kraken UI)"};
            final int first = two ? 1 : 0;
            try {
                android.app.AlertDialog d = new android.app.AlertDialog.Builder(c)
                        .setTitle("Kraken UI")
                        .setSingleChoiceItems(modes, cur - first, new android.content.DialogInterface.OnClickListener() {
                            @Override
                            public void onClick(android.content.DialogInterface dlg, int which) {
                                nativeUiMode(which + first);
                                dlg.dismiss();
                            }
                        })
                        .setNegativeButton("Cancel", null)
                        .create();
                d.getWindow().addFlags(android.view.WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE);
                d.show();
            } catch (RuntimeException e) {
                Log.w("xi", "no mode menu: " + e);
            }
        } });
    }

    /* A second screen that takes a presentation (the AYN Thor's lower one): the pad goes there, so the
     * game has the top screen to itself. host/touch.c lays the pad out for it (touch_dual_screen). */
    private void showPadScreen() {
        if (mBrokenLibraries || padScreen != null)
            return;
        DisplayManager dm = (DisplayManager) getSystemService(Context.DISPLAY_SERVICE);
        Display[] shown = dm == null ? new Display[0] : dm.getDisplays(DisplayManager.DISPLAY_CATEGORY_PRESENTATION);
        Display here = getWindowManager().getDefaultDisplay();
        for (Display d : shown) {
            if (here != null && d.getDisplayId() == here.getDisplayId())
                continue;
            try {
                padScreen = new PadScreen(this, d);
                padScreen.show();
                Log.i("xi", "pad on display " + d.getDisplayId());
            } catch (RuntimeException e) {
                Log.w("xi", "no pad screen: " + e);
                padScreen = null;
            }
            return;
        }
    }

    private void hidePadScreen() {
        if (padScreen == null)
            return;
        padScreen.dismiss();
        padScreen = null;
        nativePadScreen(0, 0);
    }

    @Override
    protected void onResume() {
        super.onResume();
        showPadScreen();
    }

    /* The game edge to edge: the status and navigation bars hidden, a swipe from the edge shows them for a
     * moment. SDL shows them again when it sets its window's style, so they are hidden again whenever
     * they come back. */
    private boolean barsWatched;

    private void hideBars() {
        if (mBrokenLibraries || Build.VERSION.SDK_INT < 30)
            return;
        android.view.WindowInsetsController c = getWindow().getInsetsController();
        if (c == null)
            return;
        c.setSystemBarsBehavior(android.view.WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
        c.hide(android.view.WindowInsets.Type.systemBars());
        // the game's view under the bars and the cutout too: otherwise it keeps the bars' room
        // (the navigation bar's 55 rows) even with the bars hidden, and the picture is cut there
        getWindow().setDecorFitsSystemWindows(false);
        android.view.WindowManager.LayoutParams lp = getWindow().getAttributes();
        if (lp.layoutInDisplayCutoutMode
                != android.view.WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS) {
            lp.layoutInDisplayCutoutMode = android.view.WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS;
            getWindow().setAttributes(lp);
        }
        if (barsWatched)
            return;
        barsWatched = true;
        final View decor = getWindow().getDecorView();
        android.view.WindowInsets now = decor.getRootWindowInsets();
        if (now != null)
            nativeFootInset(now.getInsetsIgnoringVisibility(android.view.WindowInsets.Type.navigationBars()).bottom);
        decor.setOnApplyWindowInsetsListener(new View.OnApplyWindowInsetsListener() {
            @Override
            public android.view.WindowInsets onApplyWindowInsets(View v, android.view.WindowInsets in) {
                nativeFootInset(in.getInsetsIgnoringVisibility(android.view.WindowInsets.Type.navigationBars()).bottom);
                if (in.isVisible(android.view.WindowInsets.Type.systemBars()))
                    v.postDelayed(new Runnable() {
                        @Override
                        public void run() {
                            hideBars();
                        }
                    }, 2500);
                return v.onApplyWindowInsets(in);
            }
        });
    }

    @Override
    public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (hasFocus)
            hideBars();
    }

    @Override
    protected void onDestroy() {
        KeepAlive.stop(this);
        super.onDestroy();
    }

    @Override
    protected void onPause() {
        hidePadScreen();
        super.onPause();
    }

    // android_overlay.c: the addons' panel (the bands, Full UI's pages), w x h ARGB; null for none
    public void setPadPixels(int[] argb, int w, int h) {
        PadScreen p = padScreen;
        if (p != null)
            p.view.setPixels(argb, w, h);
    }

    public void setPadShapes(float[] shapes, String labels) {
        PadScreen p = padScreen;
        if (p != null)
            p.view.setShapes(shapes, labels.split("\n", -1));
    }

    static final class PadScreen extends Presentation {
        final PadView view;

        PadScreen(Context context, Display display) {
            super(context, display);
            view = new PadView(getContext());
            setContentView(view);
            // A touch here never takes the keys from the game: the controller keeps driving it
            getWindow().addFlags(android.view.WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE);
        }
    }

    /* The pad's own view on the second screen: drawn as Overlay draws, and every finger on it sent to
     * host/touch.c as the pad's (touch_pad_finger). */
    static final class PadView extends Overlay {
        private Bitmap panel;
        private final Paint panelPaint = new Paint(Paint.FILTER_BITMAP_FLAG);
        private final Rect panelDst = new Rect();

        PadView(Context context) {
            super(context);
            setBackgroundColor(Color.BLACK);
        }

        void setPixels(int[] argb, int w, int h) {
            synchronized (this) {
                if (argb == null || w <= 0 || h <= 0) {
                    panel = null;
                } else {
                    if (panel == null || panel.getWidth() != w || panel.getHeight() != h)
                        panel = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888);
                    panel.setPixels(argb, 0, w, 0, 0, w, h);
                }
            }
            postInvalidate();
        }

        // the sign-in's number pad, over everything while the one-time code has the focus
        private volatile boolean keypad;
        private int keyDown = -1;
        private static final String[] KEYS = {"1", "2", "3", "4", "5", "6", "7", "8", "9", "\u232B", "0", "OK"};
        private static final int[] KEY_CODES = {1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 0, 11};
        private final Paint keyPaint = new Paint(Paint.ANTI_ALIAS_FLAG);

        void setKeypad(boolean on) {
            keypad = on;
            keyDown = -1;
            postInvalidate();
        }

        // the pad's key i (0..11, left to right, top to bottom) into r
        private void keyRect(int i, RectF r) {
            float top = getHeight() * 0.14f, gap = getHeight() * 0.025f;
            float kh = (getHeight() - top - gap * 4) / 4, kw = Math.min(kh * 1.9f, (getWidth() - gap * 4) / 3);
            float left = (getWidth() - (kw * 3 + gap * 2)) / 2;
            int c = i % 3, row = i / 3;
            r.set(left + c * (kw + gap), top + row * (kh + gap), left + c * (kw + gap) + kw, top + row * (kh + gap) + kh);
        }

        private int keyAt(float x, float y) {
            RectF r = new RectF();
            for (int i = 0; i < 12; ++i) {
                keyRect(i, r);
                if (r.contains(x, y))
                    return i;
            }
            return -1;
        }

        private void drawKeypad(Canvas canvas) {
            canvas.drawColor(0xF0101018);
            float dp = getResources().getDisplayMetrics().density;
            keyPaint.setTextAlign(Paint.Align.CENTER);
            keyPaint.setStyle(Paint.Style.FILL);
            keyPaint.setColor(0xFFD8B04A);
            keyPaint.setTextSize(getHeight() * 0.055f);
            canvas.drawText("One-time password", getWidth() / 2f, getHeight() * 0.09f, keyPaint);
            RectF r = new RectF();
            for (int i = 0; i < 12; ++i) {
                keyRect(i, r);
                keyPaint.setStyle(Paint.Style.FILL);
                keyPaint.setColor(i == keyDown ? 0xFFD8B04A : i == 11 ? 0xFF3A3220 : 0xFF24222C);
                canvas.drawRoundRect(r, 14 * dp, 14 * dp, keyPaint);
                keyPaint.setStyle(Paint.Style.STROKE);
                keyPaint.setStrokeWidth(1.5f * dp);
                keyPaint.setColor(0xFF6A5A30);
                canvas.drawRoundRect(r, 14 * dp, 14 * dp, keyPaint);
                keyPaint.setStyle(Paint.Style.FILL);
                keyPaint.setColor(i == keyDown ? Color.BLACK : Color.WHITE);
                keyPaint.setTextSize(r.height() * (i == 11 ? 0.38f : 0.5f));
                canvas.drawText(KEYS[i], r.centerX(), r.centerY() + keyPaint.getTextSize() * 0.36f, keyPaint);
            }
        }

        private boolean keypadTouch(MotionEvent e) {
            int a = e.getActionMasked(), at = e.getActionIndex();
            if (a == MotionEvent.ACTION_DOWN || a == MotionEvent.ACTION_POINTER_DOWN) {
                int k = keyAt(e.getX(at), e.getY(at));
                if (k >= 0) {
                    keyDown = k;
                    nativeSigninKey(KEY_CODES[k]);
                    invalidate();
                }
            } else if (a == MotionEvent.ACTION_UP || a == MotionEvent.ACTION_POINTER_UP || a == MotionEvent.ACTION_CANCEL) {
                keyDown = -1;
                invalidate();
            }
            return true;
        }

        // the keyboard button, left of the Kraken button: the game's chat line and the keyboard
        private final RectF chat = new RectF();
        private long chatFinger = -1;

        // the Kraken button, the second screen's bottom right corner: the Kraken UI menu
        private final RectF kraken = new RectF();
        private final Paint krakenPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private long krakenFinger = -1;

        // the Kraken sheet (the Kraken button): the Trusts view, the utility addon's quick actions,
        // and the bands on or off; drawn here, over the panel, as big tiles
        private boolean sheet, gameOnly;
        private final RectF[] tiles = new RectF[8];
        private final String[] tileLabels = new String[8];
        private int tileDown = -1;
        private Bitmap emblem;
        private boolean emblemTried;

        private Bitmap emblem() {
            if (!emblemTried) {
                emblemTried = true;
                java.io.File f = new java.io.File(getContext().getExternalFilesDir(null),
                        "data/ashita/addons/fullui/art/brand_kraken.png");
                emblem = android.graphics.BitmapFactory.decodeFile(f.getPath());
            }
            return emblem;
        }

        private void layoutSheet() {
            float d = getResources().getDisplayMetrics().density, m = 14 * d;
            float top = 64 * d, bottom = kraken.top - m;
            float w = (getWidth() - 4 * m) / 3, h = (bottom - top - 2 * m) / 3;
            for (int i = 0; i < 8; ++i) {
                int col = i % 3, row = i / 3;
                if (tiles[i] == null)
                    tiles[i] = new RectF();
                tiles[i].set(m + col * (w + m), top + row * (h + m), m + col * (w + m) + w, top + row * (h + m) + h);
            }
            tileLabels[0] = nativeTrustsOn() ? "Trusts \u2713" : "Trusts";
            for (int i = 1; i <= 4; ++i)
                tileLabels[i] = nativeUtilLabel(i);
            tileLabels[5] = gameOnly ? "Show bands" : "Game only";
            tileLabels[6] = "Edit band";
            tileLabels[7] = "Gear builder";
        }

        private void drawSheet(Canvas canvas) {
            float d = getResources().getDisplayMetrics().density;
            canvas.drawColor(0xF0100E16);
            layoutSheet();
            krakenPaint.setTextAlign(Paint.Align.CENTER);
            krakenPaint.setStyle(Paint.Style.FILL);
            krakenPaint.setColor(0xFFD8B04A);
            krakenPaint.setTextSize(30 * d);
            canvas.drawText("Kraken UI", getWidth() / 2f, 44 * d, krakenPaint);
            for (int i = 0; i < 8; ++i) {
                String l = tileLabels[i];
                if (l == null)
                    continue;
                RectF r = tiles[i];
                krakenPaint.setStyle(Paint.Style.FILL);
                krakenPaint.setColor(i == tileDown ? 0xFFD8B04A : 0xFF241F30);
                canvas.drawRoundRect(r, 18 * d, 18 * d, krakenPaint);
                krakenPaint.setStyle(Paint.Style.STROKE);
                krakenPaint.setStrokeWidth(2 * d);
                krakenPaint.setColor(0xFFD8B04A);
                canvas.drawRoundRect(r, 18 * d, 18 * d, krakenPaint);
                krakenPaint.setStyle(Paint.Style.FILL);
                krakenPaint.setColor(i == tileDown ? Color.BLACK : Color.WHITE);
                krakenPaint.setTextSize(Math.min(r.height() * 0.3f, 34 * d));
                canvas.drawText(l, r.centerX(), r.centerY() + krakenPaint.getTextSize() * 0.35f, krakenPaint);
            }
            postInvalidateDelayed(500); // the quick actions' labels change (recasts)
        }

        private int tileAt(float x, float y) {
            for (int i = 0; i < 8; ++i)
                if (tileLabels[i] != null && tiles[i] != null && tiles[i].contains(x, y))
                    return i;
            return -1;
        }

        private void tileTap(int i) {
            if (i == 5) {
                gameOnly = !gameOnly;
                nativeUiMode(gameOnly ? 2 : 1);
                sheet = false;
            } else if (i == 7) {
                nativeKraken(6); // the Gear Builder, on the upper screen
                nativeUiMode(0);
                sheet = false;
            } else if (i == 6) {
                nativeKraken(5); // the band's page editor
                sheet = false;
            } else {
                nativeKraken(i);
                if (i == 0)
                    sheet = false; // the Trusts view is on the band: show it
            }
        }

        private void placeKraken() {
            // Both fit under the Status box: the band's right column, 30% wide.
            float r = Math.min(40 * getResources().getDisplayMetrics().density, getWidth() * 0.30f / 4.9f);
            float m = r * 0.3f;
            kraken.set(getWidth() - m - 2 * r, getHeight() - m - 2 * r, getWidth() - m, getHeight() - m);
            chat.set(kraken.left - m - 2 * r, kraken.top, kraken.left - m, kraken.bottom);
        }

        @Override
        protected void onDraw(Canvas canvas) {
            synchronized (this) {
                if (panel != null) {
                    panelDst.set(0, 0, getWidth(), getHeight());
                    canvas.drawBitmap(panel, null, panelDst, panelPaint);
                }
            }
            super.onDraw(canvas);
            placeKraken();
            if (sheet)
                drawSheet(canvas);
            krakenPaint.setStyle(Paint.Style.FILL);
            krakenPaint.setColor(krakenFinger >= 0 ? 0xE0D8B04A : 0xB0201C28);
            canvas.drawOval(kraken, krakenPaint);
            krakenPaint.setStyle(Paint.Style.STROKE);
            krakenPaint.setStrokeWidth(2 * getResources().getDisplayMetrics().density);
            krakenPaint.setColor(0xFFD8B04A);
            canvas.drawOval(kraken, krakenPaint);
            Bitmap em = emblem();
            if (em != null) {
                float in = kraken.width() * 0.12f;
                canvas.drawBitmap(em, null, new RectF(kraken.left + in, kraken.top + in, kraken.right - in,
                        kraken.bottom - in), panelPaint);
            } else {
                krakenPaint.setStyle(Paint.Style.FILL);
                krakenPaint.setColor(Color.WHITE);
                krakenPaint.setTextAlign(Paint.Align.CENTER);
                krakenPaint.setTextSize(kraken.height() * 0.5f);
                canvas.drawText("K", kraken.centerX(), kraken.centerY() + kraken.height() * 0.18f, krakenPaint);
            }
            // the keyboard button: a key cap's outline and three rows of keys
            krakenPaint.setStyle(Paint.Style.FILL);
            krakenPaint.setColor(chatFinger >= 0 ? 0xE0D8B04A : 0xB0201C28);
            canvas.drawOval(chat, krakenPaint);
            krakenPaint.setStyle(Paint.Style.STROKE);
            krakenPaint.setColor(0xFFD8B04A);
            canvas.drawOval(chat, krakenPaint);
            float kw = chat.width() * 0.5f, kh = chat.height() * 0.32f, cx = chat.centerX(), cy = chat.centerY();
            krakenPaint.setColor(Color.WHITE);
            canvas.drawRoundRect(cx - kw / 2, cy - kh / 2, cx + kw / 2, cy + kh / 2, kh * 0.2f, kh * 0.2f, krakenPaint);
            krakenPaint.setStyle(Paint.Style.FILL);
            for (int row = 0; row < 2; ++row)
                for (int k = 0; k < 4; ++k)
                    canvas.drawCircle(cx - kw * 0.33f + k * kw * 0.22f, cy - kh * 0.2f + row * kh * 0.3f,
                            kh * 0.06f, krakenPaint);
            canvas.drawLine(cx - kw * 0.22f, cy + kh * 0.3f, cx + kw * 0.22f, cy + kh * 0.3f, krakenPaint);
            if (keypad)
                drawKeypad(canvas);
        }

        @Override
        protected void onSizeChanged(int w, int h, int ow, int oh) {
            super.onSizeChanged(w, h, ow, oh);
            nativePadScreen(w, h);
        }

        @Override
        public boolean onTouchEvent(MotionEvent e) {
            if (keypad)
                return keypadTouch(e);
            int a = e.getActionMasked(), at = e.getActionIndex();
            long pid = e.getPointerId(at);
            if ((a == MotionEvent.ACTION_DOWN || a == MotionEvent.ACTION_POINTER_DOWN) && chatFinger < 0
                    && chat.contains(e.getX(at), e.getY(at))) {
                chatFinger = pid;
                invalidate();
                return true;
            }
            if (chatFinger >= 0 && (a == MotionEvent.ACTION_UP || a == MotionEvent.ACTION_POINTER_UP
                    || a == MotionEvent.ACTION_CANCEL) && (pid == chatFinger || a == MotionEvent.ACTION_CANCEL)) {
                boolean tap = a != MotionEvent.ACTION_CANCEL && chat.contains(e.getX(at), e.getY(at));
                chatFinger = -1;
                invalidate();
                if (tap)
                    nativeSigninKey(12);
                if (e.getPointerCount() <= 1)
                    return true;
            }
            if ((a == MotionEvent.ACTION_DOWN || a == MotionEvent.ACTION_POINTER_DOWN) && krakenFinger < 0
                    && kraken.contains(e.getX(at), e.getY(at))) {
                krakenFinger = pid;
                invalidate();
                return true;
            }
            if (krakenFinger >= 0 && (a == MotionEvent.ACTION_UP || a == MotionEvent.ACTION_POINTER_UP
                    || a == MotionEvent.ACTION_CANCEL) && (pid == krakenFinger || a == MotionEvent.ACTION_CANCEL)) {
                boolean tap = a != MotionEvent.ACTION_CANCEL && kraken.contains(e.getX(at), e.getY(at));
                krakenFinger = -1;
                invalidate();
                if (tap) {
                    sheet = !sheet;
                    tileDown = -1;
                }
                if (e.getPointerCount() <= 1)
                    return true;
            }
            if (sheet) { // the sheet takes every other finger: a tile, or a tap outside closes it
                if (a == MotionEvent.ACTION_DOWN || a == MotionEvent.ACTION_POINTER_DOWN)
                    tileDown = tileAt(e.getX(at), e.getY(at));
                else if (a == MotionEvent.ACTION_UP || a == MotionEvent.ACTION_POINTER_UP) {
                    int t = tileAt(e.getX(at), e.getY(at));
                    if (t >= 0 && t == tileDown)
                        tileTap(t);
                    else if (tileDown < 0 && t < 0)
                        sheet = false;
                    tileDown = -1;
                } else if (a == MotionEvent.ACTION_CANCEL)
                    tileDown = -1;
                invalidate();
                return true;
            }
            switch (a) {
            case MotionEvent.ACTION_DOWN:
            case MotionEvent.ACTION_POINTER_DOWN:
                nativePadFinger(0, e.getPointerId(at), e.getX(at), e.getY(at));
                break;
            case MotionEvent.ACTION_UP:
            case MotionEvent.ACTION_POINTER_UP:
                nativePadFinger(2, e.getPointerId(at), e.getX(at), e.getY(at));
                break;
            case MotionEvent.ACTION_MOVE:
                for (int i = 0; i < e.getPointerCount(); ++i)
                    nativePadFinger(1, e.getPointerId(i), e.getX(i), e.getY(i));
                break;
            case MotionEvent.ACTION_CANCEL:
                for (int i = 0; i < e.getPointerCount(); ++i)
                    nativePadFinger(3, e.getPointerId(i), e.getX(i), e.getY(i));
                break;
            default:
                return false;
            }
            return true;
        }
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        if (mBrokenLibraries || mLayout == null)
            return;
        KeepAlive.start(this); // connected with the screen off or another app in front
        /* Without this flag Android keeps a black bar where the navigation bar was, over the game and
         * the touch controls, until the keyboard opens or the player leaves and comes back. */
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_DRAWS_SYSTEM_BAR_BACKGROUNDS);
        getWindow().setNavigationBarColor(Color.TRANSPARENT);
        overlay = new Overlay(this);
        mLayout.addView(overlay,
                new ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
    }

    /* SDL's safe area leaves out the back gesture's strips and the navigation bar even while the bar
     * is hidden, and Android may first report them when the keyboard opens. The picture then shrinks
     * and stays small. Only a camera cutout covers the game, so SDL gets that inset alone. */
    @Override
    protected SDLSurface createSDLSurface(Context context) {
        return new SDLSurface(context) {
            @Override
            public WindowInsets onApplyWindowInsets(View v, WindowInsets insets) {
                if (Build.VERSION.SDK_INT >= 30)
                    super.onApplyWindowInsets(v, new WindowInsets.Builder(insets)
                            .setInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.systemGestures()
                                    | WindowInsets.Type.mandatorySystemGestures()
                                    | WindowInsets.Type.tappableElement(), Insets.NONE)
                            .build());
                return insets;
            }
        };
    }

    /* SDL zeroes the insets each time it is told to go full screen, which is whenever the game changes
     * size. Skip that when it is full screen already, and ask for the insets again after the first. */
    @Override
    protected boolean sendCommand(int command, Object data) {
        if (command != COMMAND_CHANGE_WINDOW_STYLE)
            return super.sendCommand(command, data);
        if (mFullscreenModeActive && Integer.valueOf(1).equals(data))
            return true;
        boolean sent = super.sendCommand(command, data);
        runOnUiThread(new Runnable() {
            @Override
            public void run() {
                if (mSurface != null)
                    mSurface.requestApplyInsets();
            }
        });
        return sent;
    }

    /* The game's native state cannot start over in the same process, and Android keeps a finished
     * activity's process cached. When the game is gone for good, its process goes too, so the next
     * Play starts clean. In the launcher the game has its own process (android:process ":game"). */
    @Override
    protected void onDestroy() {
        super.onDestroy();
        if (isFinishing())
            android.os.Process.killProcess(android.os.Process.myPid());
    }

    // platforms/android/android_overlay.c, from the game's thread or the UI thread
    public void setTouchShapes(float[] shapes, String labels) {
        if (overlay != null)
            overlay.setShapes(shapes, labels.split("\n", -1));
    }

    public void setWallpaper(int[] argb, int w, int h) {
        if (overlay != null)
            overlay.setWallpaper(argb == null ? null : Bitmap.createBitmap(argb, w, h, Bitmap.Config.ARGB_8888));
    }

    public void setPresentRect(int x, int y, int w, int h) {
        if (overlay != null)
            overlay.setPresentRect(new Rect(x, y, x + w, y + h));
    }

    /* A controller's sticks and hats, to SDL before any view. SDL takes them only in its surface's
     * listener, from a view with the focus and an event whose source is exactly SOURCE_JOYSTICK; one
     * it misses (a handheld's built-in controller, as the AYN Thor's) is left unhandled, and Android
     * makes the left stick d-pad keys of it and drops the right one. */
    @Override
    public boolean dispatchGenericMotionEvent(MotionEvent event) {
        if (!mBrokenLibraries && event.isFromSource(InputDevice.SOURCE_CLASS_JOYSTICK)
                && SDLControllerManager.isDeviceSDLJoystick(event.getDeviceId()))
            return SDLControllerManager.handleJoystickMotionEvent(event);
        return super.dispatchGenericMotionEvent(event);
    }

    /* Back that SDL did not take as a key (SDL_ANDROID_TRAP_BACK_BUTTON): Escape, as touch.c makes of it */
    @Override
    public void onBackPressed() {
        if (mBrokenLibraries) {
            super.onBackPressed();
            return;
        }
        SDLActivity.onNativeKeyDown(KeyEvent.KEYCODE_ESCAPE);
        if (overlay != null)
            overlay.postDelayed(new Runnable() {
                @Override
                public void run() {
                    SDLActivity.onNativeKeyUp(KeyEvent.KEYCODE_ESCAPE);
                }
            }, 80);
    }

    /* What host/touch.c asks for, drawn as the Metal back end draws it on iOS (gfx_metal.m touch_fs):
     * dark glass, lighter at the top, a light rim and a soft shadow, with a symbol or a label. The
     * shapes are in the surface's pixels, which this view's are. Not focusable, and not clickable:
     * every touch is the surface's. */
    static class Overlay extends View {
        // gfx.h's GFX_TOUCH_* and GFX_SYM_*
        static final int BACK = 0, BUTTON = 1, PILL = 2, RING = 3, KNOB = 4;
        static final int CROSS = 1, CIRCLE = 2, SQUARE = 3, TRIANGLE = 4, UP = 5, DOWN = 6, LEFT = 7, RIGHT = 8,
                PAD = 9, LOCK = 10, UNLOCK = 11;

        private float[] shapes = new float[0];
        private String[] labels = new String[0];
        private Bitmap wallpaper;
        private Rect presentRect;
        private final Paint fill = new Paint(Paint.ANTI_ALIAS_FLAG), line = new Paint(Paint.ANTI_ALIAS_FLAG),
                text = new Paint(Paint.ANTI_ALIAS_FLAG), image = new Paint(Paint.FILTER_BITMAP_FLAG);
        private final Path path = new Path();
        private final RectF box = new RectF(), arc = new RectF();
        private BlurMaskFilter shadow;
        private float shadowRadius;

        Overlay(Context context) {
            super(context);
            setFocusable(false);
            setClickable(false);
            setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
            setWillNotDraw(false);
            line.setStyle(Paint.Style.STROKE);
            line.setStrokeCap(Paint.Cap.ROUND);
            line.setStrokeJoin(Paint.Join.ROUND);
            text.setTypeface(Typeface.DEFAULT_BOLD);
            text.setTextAlign(Paint.Align.CENTER);
            text.setColor(Color.WHITE);
            image.setColorFilter(new LightingColorFilter(0xFFB3B3B3, 0)); // dimmed to 0.7
        }

        synchronized void setShapes(float[] s, String[] l) {
            shapes = s;
            labels = l;
            postInvalidateOnAnimation();
        }

        synchronized void setWallpaper(Bitmap b) {
            wallpaper = b;
            postInvalidateOnAnimation();
        }

        synchronized void setPresentRect(Rect r) {
            presentRect = r;
            postInvalidateOnAnimation();
        }

        private static int rgb(float r, float g, float b, float a) {
            return Color.argb(Math.round(Math.max(0, Math.min(1, a)) * 255), Math.round(r * 255), Math.round(g * 255),
                    Math.round(b * 255));
        }

        @Override
        protected void onDraw(Canvas canvas) {
            float[] s;
            String[] l;
            Bitmap wall;
            Rect rect;
            synchronized (this) {
                s = shapes;
                l = labels;
                wall = wallpaper;
                rect = presentRect;
            }
            if (wall != null && rect != null && !rect.isEmpty())
                drawWallpaper(canvas, wall, rect);
            for (int i = 0; i + 8 <= s.length; i += 8)
                drawShape(canvas, s[i], s[i + 1], s[i + 2], s[i + 3], (int) s[i + 4], (int) s[i + 5], s[i + 6] != 0,
                        s[i + 7], i / 8 < l.length ? l[i / 8] : "");
        }

        /* the picture over the whole view, cropped to fill it, dimmed; not over the game */
        private void drawWallpaper(Canvas canvas, Bitmap wall, Rect rect) {
            int w = getWidth(), h = getHeight();
            if (w <= 0 || h <= 0)
                return;
            float view = (float) w / h, pic = (float) wall.getWidth() / wall.getHeight();
            Rect src;
            if (pic > view) { // wider than the screen: its middle across
                int sw = Math.round(wall.getHeight() * view);
                src = new Rect((wall.getWidth() - sw) / 2, 0, (wall.getWidth() + sw) / 2, wall.getHeight());
            } else {
                int sh = Math.round(wall.getWidth() / view);
                src = new Rect(0, (wall.getHeight() - sh) / 2, wall.getWidth(), (wall.getHeight() + sh) / 2);
            }
            canvas.save();
            canvas.clipOutRect(rect);
            canvas.drawBitmap(wall, src, new Rect(0, 0, w, h), image);
            canvas.restore();
        }

        private void body(float x, float y, float hw, float hh, int kind) {
            path.reset();
            if (kind == PILL) {
                box.set(x - hw, y - hh, x + hw, y + hh);
                path.addRoundRect(box, hh, hh, Path.Direction.CW);
            } else
                path.addCircle(x, y, hw, Path.Direction.CW);
        }

        private void drawShape(Canvas canvas, float x, float y, float hw, float hh, int kind, int sym, boolean pressed,
                float alpha, String label) {
            if (kind != PILL)
                hh = hw;
            float r = Math.min(hw, hh);
            body(x, y, hw, hh, kind);
            // the shadow, a little below
            fill.setShader(null);
            fill.setColor(rgb(0, 0, 0, 0.3f * alpha));
            canvas.save();
            canvas.translate(0, r * 0.06f);
            float blur = Math.max(1, Math.round(r * 0.15f));
            if (blur != shadowRadius) {
                shadowRadius = blur;
                shadow = new BlurMaskFilter(blur, BlurMaskFilter.Blur.OUTER);
            }
            fill.setMaskFilter(shadow);
            canvas.drawPath(path, fill);
            fill.setMaskFilter(null);
            canvas.restore();
            // the glass
            float a = 0.6f, top0 = 0.30f, top1 = 0.33f, bot0 = 0.11f, bot1 = 0.13f, rim = 0.35f;
            int light, dark;
            if (kind == RING) {
                light = dark = rgb(0.1f, 0.1f, 0.1f, 0.22f * alpha);
                rim = 0.56f;
            } else if (kind == KNOB) {
                light = rgb(0.85f, 0.85f, 0.85f, 0.85f * alpha);
                dark = rgb(0.6f, 0.6f, 0.6f, 0.85f * alpha);
            } else {
                if (pressed) {
                    a = 0.8f;
                    top0 = top0 + (0.75f - top0) * 0.45f;
                    top1 = top1 + (0.75f - top1) * 0.45f;
                    bot0 = bot0 + (0.75f - bot0) * 0.45f;
                    bot1 = bot1 + (0.75f - bot1) * 0.45f;
                }
                light = rgb(top0, top0, top1, a * alpha);
                dark = rgb(bot0, bot0, bot1, a * alpha);
            }
            fill.setShader(new LinearGradient(0, y - hh, 0, y + hh, light, dark, Shader.TileMode.CLAMP));
            canvas.drawPath(path, fill);
            fill.setShader(null);
            // the rim
            line.setStrokeWidth(Math.max(1.5f, r * 0.04f));
            line.setColor(rgb(1, 1, 1, rim * alpha));
            float inset = line.getStrokeWidth() * 0.5f;
            body(x, y, hw - inset, hh - inset, kind);
            canvas.drawPath(path, line);
            // the symbol or the label
            float ink = 0.97f * alpha;
            if (kind == BACK)
                chevron(canvas, x, y, r, ink);
            else if (sym != 0)
                symbol(canvas, x, y, r, sym, ink);
            else if (label != null && !label.isEmpty()) {
                float lw = kind == PILL ? hw * 1.5f : r * 1.7f, lh = lw * 0.375f;
                text.setTextSize(lh * 0.8f);
                float tw = text.measureText(label);
                if (tw > lw)
                    text.setTextSize(lh * 0.8f * lw / tw);
                text.setColor(rgb(1, 1, 1, ink));
                Paint.FontMetrics m = text.getFontMetrics();
                canvas.drawText(label, x, y - (m.ascent + m.descent) * 0.5f, text);
            }
        }

        private void chevron(Canvas canvas, float x, float y, float r, float ink) {
            line.setStrokeWidth(r * 0.13f);
            line.setColor(rgb(1, 1, 1, ink));
            path.reset();
            path.moveTo(x + 0.08f * r, y - 0.34f * r);
            path.lineTo(x - 0.26f * r, y);
            path.lineTo(x + 0.08f * r, y + 0.34f * r);
            canvas.drawPath(path, line);
        }

        // an equilateral triangle, centre (x, y), half a side h, pointing (dx, dy)
        private void triangle(float x, float y, float h, float dx, float dy) {
            float k = (float) Math.sqrt(3.0);
            float tipx = x + dx * h * 2 / k, tipy = y + dy * h * 2 / k; // the apex, 2/3 of the height out
            float bx = x - dx * h / k, by = y - dy * h / k; // the base's middle
            path.reset();
            path.moveTo(tipx, tipy);
            path.lineTo(bx - dy * h, by + dx * h);
            path.lineTo(bx + dy * h, by - dx * h);
            path.close();
        }

        private void symbol(Canvas canvas, float x, float y, float r, int sym, float ink) {
            line.setStrokeWidth(r * 0.15f);
            fill.setShader(null);
            if (sym == CROSS) {
                line.setColor(rgb(0.49f, 0.70f, 0.95f, ink));
                float d = 0.32f * r;
                canvas.drawLine(x - d, y - d, x + d, y + d, line);
                canvas.drawLine(x - d, y + d, x + d, y - d, line);
            } else if (sym == CIRCLE) {
                line.setColor(rgb(1.0f, 0.45f, 0.45f, ink));
                canvas.drawCircle(x, y, 0.34f * r, line);
            } else if (sym == SQUARE) {
                line.setColor(rgb(0.93f, 0.62f, 0.86f, ink));
                line.setStrokeWidth(r * 0.14f);
                float d = 0.29f * r;
                canvas.drawRect(x - d, y - d, x + d, y + d, line);
            } else if (sym == TRIANGLE) {
                line.setColor(rgb(0.30f, 0.90f, 0.66f, ink));
                line.setStrokeWidth(r * 0.14f);
                triangle(x, y + 0.06f * r, 0.36f * r, 0, -1);
                canvas.drawPath(path, line);
            } else if (sym >= UP && sym <= RIGHT) {
                fill.setColor(rgb(1, 1, 1, ink));
                triangle(x, y, 0.3f * r, sym == LEFT ? -1 : sym == RIGHT ? 1 : 0, sym == UP ? -1 : sym == DOWN ? 1 : 0);
                canvas.drawPath(path, fill);
            } else if (sym == PAD) {
                fill.setColor(rgb(1, 1, 1, ink));
                box.set(x - 0.42f * r, y - 0.24f * r, x + 0.42f * r, y + 0.20f * r);
                canvas.drawRoundRect(box, 0.12f * r, 0.12f * r, fill);
                canvas.drawCircle(x - 0.33f * r, y + 0.12f * r, 0.17f * r, fill);
                canvas.drawCircle(x + 0.33f * r, y + 0.12f * r, 0.17f * r, fill);
                fill.setColor(rgb(0.2f, 0.2f, 0.22f, ink)); // the D-pad and two buttons, cut out
                canvas.drawRect(x - 0.37f * r, y - 0.052f * r, x - 0.17f * r, y + 0.012f * r, fill);
                canvas.drawRect(x - 0.302f * r, y - 0.12f * r, x - 0.238f * r, y + 0.08f * r, fill);
                canvas.drawCircle(x + 0.24f * r, y - 0.07f * r, 0.045f * r, fill);
                canvas.drawCircle(x + 0.33f * r, y + 0.02f * r, 0.045f * r, fill);
            } else if (sym == LOCK || sym == UNLOCK) {
                fill.setColor(rgb(1, 1, 1, ink));
                box.set(x - 0.28f * r, y - 0.06f * r, x + 0.28f * r, y + 0.34f * r);
                canvas.drawRoundRect(box, 0.05f * r, 0.05f * r, fill);
                line.setColor(rgb(1, 1, 1, ink));
                line.setStrokeWidth(0.12f * r);
                // the shackle: an arch over two legs, lifted and to the right when open
                float cx = x + (sym == LOCK ? 0 : 0.12f * r), cy = y + (sym == LOCK ? -0.1f * r : -0.22f * r);
                path.reset();
                path.moveTo(cx - 0.18f * r, cy + 0.14f * r);
                path.lineTo(cx - 0.18f * r, cy);
                arc.set(cx - 0.18f * r, cy - 0.18f * r, cx + 0.18f * r, cy + 0.18f * r);
                path.arcTo(arc, 180, 180);
                path.lineTo(cx + 0.18f * r, cy + 0.14f * r);
                canvas.drawPath(path, line);
            }
        }
    }

    @Override
    protected String[] getLibraries() {
        return new String[] {"SDL3", "main"};
    }

    /* The game build the launcher names (EXTRA_BUILD, a label such as 2026-12-03). */
    public static final String EXTRA_BUILD = "com.rubymatrix.xionanything.BUILD";

    /* That build's game, one of the APK's libgame_<build>.so (tools/build_android_apk.py), or null. */
    private File gameLibrary() {
        String build = getIntent().getStringExtra(EXTRA_BUILD);
        if (build == null || build.isEmpty())
            return null;
        File lib = new File(getApplicationInfo().nativeLibraryDir, "libgame_" + build.replace('-', '_') + ".so");
        return lib.isFile() ? lib : null;
    }

    /* SDL finds SDL_main with dlsym in this library and the ones it needs. host/android_main.c names
     * the game build's addresses, so it is in libgame.so (which needs libmain.so). */
    @Override
    protected String getMainSharedObject() {
        File game = gameLibrary();
        return game != null ? game.getAbsolutePath() : super.getMainSharedObject();
    }

    /* libmain.so (the host) is built without the game. libgame.so needs libmain.so, whose game
     * symbols it holds: loading libgame.so first loads libmain.so as its dependency, in one group, so
     * each resolves the other's. SDL's own load of libmain.so then finds it loaded. An APK built with
     * the game in libmain.so has no libgame.so. */
    @Override
    public void loadLibraries() {
        // The launcher's environment for the game (its sign-in: FFXI_PASSWORD,
        // FFXI_LSB_SESSION, as host64 has them on a PC), set before the game's
        // code runs. This activity runs in the game's own process
        // (android:process), so the values go no further.
        String[] env = getIntent().getStringArrayExtra(EXTRA_ENV);
        for (String pair : env == null ? new String[0] : env) {
            int eq = pair.indexOf('=');
            if (eq > 0) {
                try {
                    android.system.Os.setenv(pair.substring(0, eq), pair.substring(eq + 1), true);
                } catch (android.system.ErrnoException e) {
                    Log.w("xi", "could not set " + pair.substring(0, eq));
                }
            }
        }
        File game = gameLibrary();
        System.loadLibrary("SDL3");
        if (game != null)
            System.load(game.getAbsolutePath());
        System.loadLibrary("main");
    }

    /* The folder the launcher's phone page put the game in when the player chose one (its Game Location:
     * internal storage or an SD card, outside this app's own files, so it outlives the app and file
     * managers see it): game-dir.txt in this app's files, one line, the folder holding "FINAL FANTASY
     * XI" and "PlayOnlineViewer". null: none chosen, the game is in this app's files. */
    private static File chosenGameDir(File base) {
        File note = new File(base, "game-dir.txt");
        if (!note.isFile())
            return null;
        try (BufferedReader in = new BufferedReader(new FileReader(note))) {
            String line = in.readLine();
            return line == null || line.trim().isEmpty() ? null : new File(line.trim());
        } catch (IOException e) {
            return null;
        }
    }

    private boolean canReadAnywhere() {
        if (Build.VERSION.SDK_INT >= 30)
            return Environment.isExternalStorageManager();
        return checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED;
    }

    /* From the game's thread (getArguments): a game folder outside this app's files needs All files access
     * (Android 11+) or the storage permission (before it). Asked for once on the UI thread - the Settings
     * switch for this app, or the permission dialog - and waited for here, so the game starts with it. */
    private void waitForStorageAccess() {
        if (canReadAnywhere())
            return;
        runOnUiThread(new Runnable() {
            @Override
            public void run() {
                Toast.makeText(GameActivity.this, "Allow All files access so XI on Anything can read the game in the folder you chose.",
                        Toast.LENGTH_LONG).show();
                if (Build.VERSION.SDK_INT >= 30) {
                    try {
                        startActivity(new Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                                Uri.parse("package:" + getPackageName())));
                    } catch (RuntimeException e) { // a device without that screen: the list of all apps
                        startActivity(new Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION));
                    }
                } else
                    requestPermissions(new String[] {Manifest.permission.READ_EXTERNAL_STORAGE,
                            Manifest.permission.WRITE_EXTERNAL_STORAGE}, 1);
            }
        });
        while (!canReadAnywhere()) {
            try {
                Thread.sleep(500);
            } catch (InterruptedException e) {
                return;
            }
        }
        Log.i("xi", "storage access granted");
    }

    /* The arguments an app that starts the game (the launcher) adds to the default command line: a
     * String[] extra on the intent that starts BuildActivity, which hands it on. */
    public static final String EXTRA_ARGS = "com.rubymatrix.xionanything.ARGS";
    /* And its environment for the game: a String[] of NAME=value. */
    public static final String EXTRA_ENV = "com.rubymatrix.xionanything.ENV";

    // run.args (one argument per line) replaces the default command line
    // below. The game is the "FINAL FANTASY XI" folder (with the PlayOnline
    // viewer beside it) that the launcher's phone page copies here or into
    // the folder it chose (game-dir.txt), else an older setup's "game". The
    // base registry is the APK's own. No --server: the sign-in screen's
    // server (or an account the launcher sent) is used.
    @Override
    protected String[] getArguments() {
        File base = getExternalFilesDir(null);
        File data = new File(base, "data");
        data.mkdirs();
        if (getIntent().getBooleanExtra("gfx_test", false))
            return new String[] {"--data-dir", data.getPath(), "--android-gfx-test"};
        File plan = new File(base, "run.args");
        if (plan.isFile()) {
            ArrayList<String> args = new ArrayList<>();
            try (BufferedReader in = new BufferedReader(new FileReader(plan))) {
                String line;
                while ((line = in.readLine()) != null)
                    if (!line.isEmpty())
                        args.add(line);
                return args.toArray(new String[0]);
            } catch (IOException e) {
                throw new IllegalStateException(e);
            }
        }
        File game = new File(base, "FINAL FANTASY XI");
        File chosen = chosenGameDir(base);
        if (chosen != null) {
            waitForStorageAccess();
            game = new File(chosen, "FINAL FANTASY XI");
        } else if (!game.isDirectory())
            game = new File(base, "game");
        File reg = new File(getFilesDir(), "ffxi.reg");
        try (InputStream in = getAssets().open("ffxi.reg"); OutputStream out = new FileOutputStream(reg)) {
            byte[] buf = new byte[8192];
            for (int n; (n = in.read(buf)) > 0;)
                out.write(buf, 0, n);
        } catch (IOException e) {
            reg = new File(base, "ffxi.reg"); // a build without the asset: one put there by hand
        }
        ArrayList<String> args = new ArrayList<>(Arrays.asList("--game", game.getPath(), "--data-dir", data.getPath(),
                "--reg", reg.getPath(), "--reg-overlay", new File(data, "settings.reg").getPath(), "--user-dir",
                new File(data, "USER").getPath(), "--aspect", "off", "--android-addons", "1"));
        // the launcher's, when it started the game (an account's server and options), after these
        String[] extra = getIntent().getStringArrayExtra(EXTRA_ARGS);
        if (extra != null)
            args.addAll(Arrays.asList(extra));
        return args.toArray(new String[0]);
    }

    /* Saved sign-in passwords (host/signin/keychain.c, from any thread): each one encrypted with an AES key
     * that the Android Keystore makes and keeps (it never leaves the Keystore, and with a secure lock
     * screen it is in the device's hardware), the ciphertext in this app's private preferences. No
     * password is written anywhere in the clear. Keys are the sign-in's ("lsb:server:user"). */
    private static final String KEY_ALIAS = "xi-signin";

    private static SecretKey keychainKey() throws Exception {
        KeyStore ks = KeyStore.getInstance("AndroidKeyStore");
        ks.load(null);
        if (ks.containsAlias(KEY_ALIAS))
            return ((KeyStore.SecretKeyEntry) ks.getEntry(KEY_ALIAS, null)).getSecretKey();
        KeyGenerator gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore");
        gen.init(new KeyGenParameterSpec.Builder(KEY_ALIAS, KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build());
        return gen.generateKey();
    }

    private SharedPreferences keychainStore() {
        return getSharedPreferences("keychain", MODE_PRIVATE);
    }

    // the entry's name: the key, as a Base64 that preferences' XML keeps as it is
    private static String keychainEntry(String key) {
        return Base64.encodeToString(key.getBytes(StandardCharsets.UTF_8), Base64.NO_WRAP | Base64.URL_SAFE);
    }

    public synchronized boolean keychainSet(String key, byte[] password) {
        try {
            Cipher c = Cipher.getInstance("AES/GCM/NoPadding");
            c.init(Cipher.ENCRYPT_MODE, keychainKey());
            byte[] iv = c.getIV(), sealed = c.doFinal(password);
            byte[] blob = new byte[1 + iv.length + sealed.length];
            blob[0] = (byte) iv.length;
            System.arraycopy(iv, 0, blob, 1, iv.length);
            System.arraycopy(sealed, 0, blob, 1 + iv.length, sealed.length);
            return keychainStore().edit().putString(keychainEntry(key), Base64.encodeToString(blob, Base64.NO_WRAP)).commit();
        } catch (Exception e) {
            Log.w("XI", "keychain: not saved: " + e);
            return false;
        } finally {
            Arrays.fill(password, (byte) 0);
        }
    }

    public synchronized byte[] keychainGet(String key) {
        String text = keychainStore().getString(keychainEntry(key), null);
        if (text == null)
            return null;
        try {
            byte[] blob = Base64.decode(text, Base64.NO_WRAP);
            int n = blob[0];
            Cipher c = Cipher.getInstance("AES/GCM/NoPadding");
            c.init(Cipher.DECRYPT_MODE, keychainKey(), new GCMParameterSpec(128, blob, 1, n));
            return c.doFinal(blob, 1 + n, blob.length - 1 - n);
        } catch (Exception e) {
            Log.w("XI", "keychain: unreadable: " + e); // the Keystore's key gone (a restored backup, say)
            return null;
        }
    }

    public synchronized void keychainDelete(String key) {
        keychainStore().edit().remove(keychainEntry(key)).commit();
    }
}
