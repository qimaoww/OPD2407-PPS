package com.opd2407.pps;

import android.app.Activity;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.res.ColorStateList;
import android.content.res.Configuration;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.ClipDrawable;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.LayerDrawable;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.ScrollView;
import android.widget.SeekBar;
import android.widget.TextView;
import android.widget.Toast;

import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicLong;

public class MainActivity extends Activity {
    private static final int MIN_WATT = 18;
    private static final int MAX_WATT = 55;
    private static final long POLL_INTERVAL_MS = 2500L;

    private ThemePalette pal;
    private ExecutorService executor;
    private Handler mainHandler;

    // Header
    private LinearLayout linkModePill;
    private View linkModeDot;
    private TextView linkModeText;
    private TextView refreshBtn;

    // Floating overlay toast pill (never inserted into flow, zero layout shift)
    private TextView floatingToast;
    private final Runnable hideToastTask = () -> {
        if (floatingToast != null) {
            floatingToast.animate().alpha(0f).setDuration(180).withEndAction(() -> {
                if (floatingToast != null) floatingToast.setVisibility(View.GONE);
            }).start();
        }
    };

    // Hero status banner (prominent large status - zero tiny text)
    private LinearLayout heroBadgeBox;
    private View heroBadgeDot;
    private TextView heroMainStatus;
    private TextView heroSubStatus;
    private TextView heroPillCooldown;
    private TextView heroPillLed;

    // Power card
    private LinearLayout protoChip;
    private View protoDot;
    private TextView protoText;
    private TextView powerVal;
    private TextView powerVi;
    private ProgressBar powerBar;
    private TextView battSoc;
    private TextView battTemp;
    private TextView battVolt;
    private TextView battCurr;

    // KSU / Standalone module live data card
    private TextView ksuCardTitle;
    private TextView ksuModuleKoState;
    private TextView ksuLblChannel;
    private TextView ksuValChannel;
    private TextView ksuLblConfig;
    private TextView ksuValConfig;
    private TextView ksuValBoost;
    private TextView ksuValFuse;

    // Control card
    private TextView wattVal;
    private TextView seg33;
    private TextView seg45;
    private TextView seg55;
    private SeekBar wattSeek;
    private TextView applyBtn;
    private TextView disableBtn;
    private TextView boostStateText;
    private NativeSwitch boostSwitch;
    private TextView autoBootStateText;
    private NativeSwitch autoBootSwitch;

    // Log card
    private TextView copyBtn;
    private TextView logOutput;
    private ScrollView logScroll;

    private boolean busy = false;
    private boolean userTouchedWatt = false;
    private boolean isResumed = false;
    private boolean firstResumeHandled = false;
    private int selectedWatt = 55;
    private final AtomicLong stateSeq = new AtomicLong(0);

    private Map<String, String> lastStatus = null;
    private boolean lastViaDaemon = false;
    private String lastLogs = "--";

    private final Runnable pollTask = () -> {
        if (isResumed && !busy) {
            fetchStatus(true);
        }
        schedulePoll();
    };

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        executor = Executors.newSingleThreadExecutor();
        mainHandler = new Handler(Looper.getMainLooper());
        rebuildUi();
        fetchStatus(false);
        fetchLogs();
    }

    @Override
    protected void onResume() {
        super.onResume();
        isResumed = true;
        if (firstResumeHandled) {
            fetchStatus(false);
            fetchLogs();
        } else {
            firstResumeHandled = true;
        }
        schedulePoll();
    }

    @Override
    protected void onPause() {
        super.onPause();
        isResumed = false;
        mainHandler.removeCallbacks(pollTask);
    }

    @Override
    public void onConfigurationChanged(Configuration newConfig) {
        super.onConfigurationChanged(newConfig);
        rebuildUi();
        if (lastStatus != null) {
            renderStatus(lastStatus, lastViaDaemon);
        }
        if (logOutput != null) {
            logOutput.setText(lastLogs);
        }
    }

    @Override
    protected void onDestroy() {
        super.onDestroy();
        mainHandler.removeCallbacks(pollTask);
        mainHandler.removeCallbacks(hideToastTask);
        if (executor != null) {
            executor.shutdownNow();
        }
    }

    private void schedulePoll() {
        mainHandler.removeCallbacks(pollTask);
        if (isResumed) {
            mainHandler.postDelayed(pollTask, POLL_INTERVAL_MS);
        }
    }

    private boolean isNightMode() {
        int flags = getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK;
        return flags == Configuration.UI_MODE_NIGHT_YES;
    }

    private boolean isWideLayout() {
        return getResources().getConfiguration().screenWidthDp >= 700;
    }

    private int dp(float v) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics()));
    }

    private GradientDrawable roundedBox(int fill, int stroke, float radiusDp, float strokeDp) {
        GradientDrawable d = new GradientDrawable();
        d.setColor(fill);
        d.setCornerRadius(dp(radiusDp));
        if (strokeDp > 0) {
            d.setStroke(Math.max(1, dp(strokeDp)), stroke);
        }
        return d;
    }

    private GradientDrawable circleDot(int color, int sizeDp) {
        GradientDrawable d = new GradientDrawable();
        d.setShape(GradientDrawable.OVAL);
        d.setColor(color);
        d.setSize(dp(sizeDp), dp(sizeDp));
        return d;
    }

    @SuppressWarnings("deprecation")
    private void applySystemBarTheme() {
        Window w = getWindow();
        w.setStatusBarColor(pal.bg);
        w.setNavigationBarColor(pal.bg);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            WindowInsetsController c = w.getInsetsController();
            if (c != null) {
                int mask = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                        | WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
                c.setSystemBarsAppearance(pal.dark ? 0 : mask, mask);
            }
        } else {
            View decor = w.getDecorView();
            int f = decor.getSystemUiVisibility();
            if (pal.dark) {
                f &= ~View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR;
                f &= ~View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
            } else {
                f |= View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR;
                f |= View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
            }
            decor.setSystemUiVisibility(f);
        }
    }

    private void rebuildUi() {
        pal = ThemePalette.of(isNightMode());
        boolean wide = isWideLayout();

        FrameLayout rootFrame = new FrameLayout(this);
        rootFrame.setBackgroundColor(pal.bg);
        rootFrame.setOnApplyWindowInsetsListener((v, insets) -> {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                android.graphics.Insets sys = insets.getInsets(WindowInsets.Type.systemBars());
                v.setPadding(sys.left, sys.top, sys.right, sys.bottom);
                return WindowInsets.CONSUMED;
            } else {
                @SuppressWarnings("deprecation")
                int top = insets.getSystemWindowInsetTop();
                @SuppressWarnings("deprecation")
                int bottom = insets.getSystemWindowInsetBottom();
                @SuppressWarnings("deprecation")
                int left = insets.getSystemWindowInsetLeft();
                @SuppressWarnings("deprecation")
                int right = insets.getSystemWindowInsetRight();
                v.setPadding(left, top, right, bottom);
                return insets.consumeSystemWindowInsets();
            }
        });

        ScrollView outerScroll = new ScrollView(this);
        outerScroll.setFillViewport(true);
        outerScroll.setOverScrollMode(View.OVER_SCROLL_NEVER);
        outerScroll.setVerticalScrollBarEnabled(false);

        FrameLayout centerHolder = new FrameLayout(this);

        LinearLayout contentWrap = new LinearLayout(this);
        contentWrap.setOrientation(LinearLayout.VERTICAL);
        int hPad = dp(wide ? 30 : 16);
        int vPadTop = dp(wide ? 18 : 12);
        int vPadBot = dp(wide ? 24 : 20);
        contentWrap.setPadding(hPad, vPadTop, hPad, vPadBot);

        int maxW = dp(1120);
        int screenW = getResources().getDisplayMetrics().widthPixels;
        FrameLayout.LayoutParams wrapLp = new FrameLayout.LayoutParams(
                Math.min(screenW, maxW), ViewGroup.LayoutParams.WRAP_CONTENT);
        wrapLp.gravity = Gravity.CENTER_HORIZONTAL | Gravity.TOP;
        centerHolder.addView(contentWrap, wrapLp);

        outerScroll.addView(centerHolder, new ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        rootFrame.addView(outerScroll, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

        // 1. Header
        contentWrap.addView(buildHeader());

        // 2. Hero Status Banner (Full-width, large bold typography)
        LinearLayout heroBanner = buildHeroBanner(wide);
        LinearLayout.LayoutParams heroLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        heroLp.bottomMargin = dp(16);
        contentWrap.addView(heroBanner, heroLp);

        // 4. Main 2-Column Balanced Grid
        LinearLayout grid = new LinearLayout(this);
        grid.setOrientation(wide ? LinearLayout.HORIZONTAL : LinearLayout.VERTICAL);

        LinearLayout leftCol = new LinearLayout(this);
        leftCol.setOrientation(LinearLayout.VERTICAL);
        leftCol.addView(buildPowerCard());
        LinearLayout ksuCard = buildKsuDataCard();
        LinearLayout.LayoutParams ksuLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                wide ? 0 : ViewGroup.LayoutParams.WRAP_CONTENT,
                wide ? 1f : 0f);
        ksuLp.topMargin = dp(16);
        leftCol.addView(ksuCard, ksuLp);

        LinearLayout rightCol = new LinearLayout(this);
        rightCol.setOrientation(LinearLayout.VERTICAL);
        rightCol.addView(buildControlCard());
        LinearLayout logCard = buildLogCard(wide);
        LinearLayout.LayoutParams logLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                wide ? 0 : ViewGroup.LayoutParams.WRAP_CONTENT,
                wide ? 1f : 0f);
        logLp.topMargin = dp(16);
        rightCol.addView(logCard, logLp);

        if (wide) {
            LinearLayout.LayoutParams leftLp = new LinearLayout.LayoutParams(
                    0, ViewGroup.LayoutParams.MATCH_PARENT, 49f);
            leftLp.rightMargin = dp(9);
            LinearLayout.LayoutParams rightLp = new LinearLayout.LayoutParams(
                    0, ViewGroup.LayoutParams.MATCH_PARENT, 51f);
            rightLp.leftMargin = dp(9);
            grid.addView(leftCol, leftLp);
            grid.addView(rightCol, rightLp);
        } else {
            LinearLayout.LayoutParams leftLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            leftLp.bottomMargin = dp(16);
            LinearLayout.LayoutParams rightLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            grid.addView(leftCol, leftLp);
            grid.addView(rightCol, rightLp);
        }

        contentWrap.addView(grid, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // Floating overlay toast pill on rootFrame (zero layout shift!)
        floatingToast = new TextView(this);
        floatingToast.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
        floatingToast.setTypeface(Typeface.DEFAULT_BOLD);
        floatingToast.setPadding(dp(20), dp(11), dp(20), dp(11));
        floatingToast.setElevation(dp(8));
        floatingToast.setVisibility(View.GONE);
        floatingToast.setAlpha(0f);
        FrameLayout.LayoutParams toastLp = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL);
        toastLp.bottomMargin = dp(26);
        toastLp.leftMargin = dp(24);
        toastLp.rightMargin = dp(24);
        rootFrame.addView(floatingToast, toastLp);

        setContentView(rootFrame);
        applySystemBarTheme();
        syncWattUi(selectedWatt);
    }

    private View buildHeader() {
        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(46));
        lp.bottomMargin = dp(14);
        row.setLayoutParams(lp);

        LinearLayout brand = new LinearLayout(this);
        brand.setOrientation(LinearLayout.HORIZONTAL);
        brand.setGravity(Gravity.CENTER_VERTICAL);

        View dot = new View(this);
        dot.setBackground(circleDot(pal.accent, 11));
        LinearLayout.LayoutParams dotLp = new LinearLayout.LayoutParams(dp(11), dp(11));
        dotLp.rightMargin = dp(10);
        brand.addView(dot, dotLp);

        TextView title = new TextView(this);
        title.setText("OPD2407-PPS");
        title.setTextColor(pal.text);
        title.setTextSize(TypedValue.COMPLEX_UNIT_SP, 20);
        title.setTypeface(Typeface.DEFAULT_BOLD);
        brand.addView(title);

        row.addView(brand, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        // Link mode pill (14sp SemiBold - prominent, never tiny)
        linkModePill = buildPill("--", 14);
        linkModeDot = linkModePill.getChildAt(0);
        linkModeText = (TextView) linkModePill.getChildAt(1);
        LinearLayout.LayoutParams pillLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, dp(36));
        pillLp.rightMargin = dp(10);
        row.addView(linkModePill, pillLp);

        refreshBtn = new TextView(this);
        refreshBtn.setText("刷新");
        refreshBtn.setTextColor(pal.textSec);
        refreshBtn.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
        refreshBtn.setTypeface(Typeface.DEFAULT_BOLD);
        refreshBtn.setGravity(Gravity.CENTER);
        refreshBtn.setPadding(dp(16), 0, dp(16), 0);
        refreshBtn.setBackground(roundedBox(pal.surface, pal.border, 10, 1));
        refreshBtn.setOnClickListener(v -> {
            fetchStatus(false);
            fetchLogs();
        });
        row.addView(refreshBtn, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, dp(36)));

        return row;
    }

    private LinearLayout buildHeroBanner(boolean wide) {
        LinearLayout banner = new LinearLayout(this);
        banner.setOrientation(wide ? LinearLayout.HORIZONTAL : LinearLayout.VERTICAL);
        banner.setGravity(wide ? Gravity.CENTER_VERTICAL : Gravity.START);
        banner.setPadding(dp(22), dp(18), dp(22), dp(18));
        banner.setBackground(roundedBox(pal.surface, pal.border, 20, 1));

        LinearLayout left = new LinearLayout(this);
        left.setOrientation(LinearLayout.HORIZONTAL);
        left.setGravity(Gravity.CENTER_VERTICAL);

        heroBadgeBox = new LinearLayout(this);
        heroBadgeBox.setGravity(Gravity.CENTER);
        heroBadgeBox.setBackground(roundedBox(pal.well, pal.borderWell, 14, 1));
        heroBadgeDot = new View(this);
        heroBadgeDot.setBackground(circleDot(pal.textMuted, 13));
        heroBadgeBox.addView(heroBadgeDot, new LinearLayout.LayoutParams(dp(13), dp(13)));
        LinearLayout.LayoutParams bLp = new LinearLayout.LayoutParams(dp(46), dp(46));
        bLp.rightMargin = dp(14);
        left.addView(heroBadgeBox, bLp);

        LinearLayout titles = new LinearLayout(this);
        titles.setOrientation(LinearLayout.VERTICAL);

        heroMainStatus = new TextView(this);
        heroMainStatus.setText("正在读取 KSU 模块状态...");
        heroMainStatus.setTextColor(pal.text);
        heroMainStatus.setTextSize(TypedValue.COMPLEX_UNIT_SP, wide ? 21 : 19);
        heroMainStatus.setTypeface(Typeface.DEFAULT_BOLD);
        titles.addView(heroMainStatus);

        heroSubStatus = new TextView(this);
        heroSubStatus.setText("OPD2407 · 零刷分区运行时控制");
        heroSubStatus.setTextColor(pal.textMuted);
        heroSubStatus.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
        LinearLayout.LayoutParams subLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        subLp.topMargin = dp(3);
        titles.addView(heroSubStatus, subLp);

        left.addView(titles, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        if (wide) {
            banner.addView(left, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        } else {
            banner.addView(left, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        }

        // Right pills: COOL_DOWN & LED_ON state (14sp Bold)
        LinearLayout pills = new LinearLayout(this);
        pills.setOrientation(LinearLayout.HORIZONTAL);
        pills.setGravity(Gravity.CENTER_VERTICAL);

        heroPillCooldown = buildHeroTag("温控: --", true);
        LinearLayout.LayoutParams p1Lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, dp(38));
        p1Lp.rightMargin = dp(10);
        pills.addView(heroPillCooldown, p1Lp);

        heroPillLed = buildHeroTag("亮屏: --", false);
        pills.addView(heroPillLed, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, dp(38)));

        LinearLayout.LayoutParams pillsLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        if (!wide) pillsLp.topMargin = dp(12);
        banner.addView(pills, pillsLp);

        return banner;
    }

    private TextView buildHeroTag(String text, boolean mono) {
        TextView tv = new TextView(this);
        tv.setText(text);
        tv.setTextColor(pal.textSec);
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
        tv.setTypeface(mono ? Typeface.MONOSPACE : Typeface.DEFAULT, Typeface.BOLD);
        tv.setGravity(Gravity.CENTER);
        tv.setPadding(dp(14), 0, dp(14), 0);
        tv.setBackground(roundedBox(pal.well, pal.borderWell, 10, 1));
        return tv;
    }

    private LinearLayout buildPill(String initialText, float spSize) {
        LinearLayout pill = new LinearLayout(this);
        pill.setOrientation(LinearLayout.HORIZONTAL);
        pill.setGravity(Gravity.CENTER_VERTICAL);
        pill.setPadding(dp(13), 0, dp(13), 0);
        pill.setBackground(roundedBox(pal.well, pal.border, 999, 1));

        View dot = new View(this);
        dot.setBackground(circleDot(pal.textMuted, 8));
        LinearLayout.LayoutParams dotLp = new LinearLayout.LayoutParams(dp(8), dp(8));
        dotLp.rightMargin = dp(7);
        pill.addView(dot, dotLp);

        TextView tv = new TextView(this);
        tv.setText(initialText);
        tv.setTextColor(pal.textSec);
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, spSize);
        tv.setTypeface(Typeface.DEFAULT_BOLD);
        pill.addView(tv);
        return pill;
    }

    private void stylePill(LinearLayout pill, View dot, TextView tv, int textColor, int bg, int border) {
        pill.setBackground(roundedBox(bg, border, 999, 1));
        dot.setBackground(circleDot(textColor, 8));
        tv.setTextColor(textColor);
    }

    private LinearLayout buildCard() {
        LinearLayout card = new LinearLayout(this);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(dp(22), dp(20), dp(22), dp(20));
        card.setBackground(roundedBox(pal.surface, pal.border, 20, 1));
        return card;
    }

    private TextView buildCardTitle(String text) {
        TextView tv = new TextView(this);
        tv.setText(text);
        tv.setTextColor(pal.text);
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, 16);
        tv.setTypeface(Typeface.DEFAULT_BOLD);
        return tv;
    }

    private LinearLayout buildPowerCard() {
        LinearLayout card = buildCard();

        LinearLayout top = new LinearLayout(this);
        top.setOrientation(LinearLayout.HORIZONTAL);
        top.setGravity(Gravity.CENTER_VERTICAL);
        top.addView(buildCardTitle("实时功率"),
                new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        protoChip = buildPill("未接入充电器", 13);
        protoDot = protoChip.getChildAt(0);
        protoText = (TextView) protoChip.getChildAt(1);
        top.addView(protoChip, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, dp(32)));
        card.addView(top);

        // Big power readout
        LinearLayout pLine = new LinearLayout(this);
        pLine.setOrientation(LinearLayout.HORIZONTAL);
        pLine.setGravity(Gravity.BOTTOM);
        LinearLayout.LayoutParams pLineLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        pLineLp.topMargin = dp(12);
        pLine.setLayoutParams(pLineLp);

        LinearLayout pBig = new LinearLayout(this);
        pBig.setOrientation(LinearLayout.HORIZONTAL);
        pBig.setGravity(Gravity.BOTTOM);

        powerVal = new TextView(this);
        powerVal.setText("--");
        powerVal.setTextColor(pal.text);
        powerVal.setTextSize(TypedValue.COMPLEX_UNIT_SP, 46);
        powerVal.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        powerVal.setIncludeFontPadding(false);
        pBig.addView(powerVal);

        TextView unit = new TextView(this);
        unit.setText(" W");
        unit.setTextColor(pal.textMuted);
        unit.setTextSize(TypedValue.COMPLEX_UNIT_SP, 20);
        unit.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        unit.setPadding(0, 0, 0, dp(4));
        pBig.addView(unit);

        pLine.addView(pBig, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        powerVi = new TextView(this);
        powerVi.setText("-- V · -- A");
        powerVi.setTextColor(pal.ok);
        powerVi.setTextSize(TypedValue.COMPLEX_UNIT_SP, 16);
        powerVi.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        powerVi.setPadding(0, 0, 0, dp(5));
        pLine.addView(powerVi);
        card.addView(pLine);

        // 8dp sleek progress bar
        powerBar = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        powerBar.setMax(550);
        powerBar.setProgress(0);
        GradientDrawable barTrack = roundedBox(pal.barBg, 0, 999, 0);
        GradientDrawable barFill = roundedBox(pal.accent, 0, 999, 0);
        ClipDrawable clip = new ClipDrawable(barFill, Gravity.START, ClipDrawable.HORIZONTAL);
        LayerDrawable layers = new LayerDrawable(new Drawable[]{barTrack, clip});
        layers.setId(0, android.R.id.background);
        layers.setId(1, android.R.id.progress);
        powerBar.setProgressDrawable(layers);
        LinearLayout.LayoutParams barLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(8));
        barLp.topMargin = dp(14);
        barLp.bottomMargin = dp(16);
        card.addView(powerBar, barLp);

        // 2x2 Telemetry grid
        LinearLayout row1 = new LinearLayout(this);
        row1.setOrientation(LinearLayout.HORIZONTAL);
        battSoc = addWell(row1, "电池电量", pal.text, 19, true, true);
        battTemp = addWell(row1, "电池温度", pal.warn, 19, true, false);
        LinearLayout.LayoutParams r1Lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        r1Lp.bottomMargin = dp(11);
        card.addView(row1, r1Lp);

        LinearLayout row2 = new LinearLayout(this);
        row2.setOrientation(LinearLayout.HORIZONTAL);
        battVolt = addWell(row2, "电池电压", pal.text, 19, true, true);
        battCurr = addWell(row2, "实时电流", pal.ok, 19, true, false);
        card.addView(row2, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        return card;
    }

    private LinearLayout buildKsuDataCard() {
        LinearLayout card = buildCard();

        LinearLayout top = new LinearLayout(this);
        top.setOrientation(LinearLayout.HORIZONTAL);
        top.setGravity(Gravity.CENTER_VERTICAL);
        ksuCardTitle = buildCardTitle("KSU 模块状态");
        top.addView(ksuCardTitle,
                new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        ksuModuleKoState = new TextView(this);
        ksuModuleKoState.setText("读取中...");
        ksuModuleKoState.setTextColor(pal.textMuted);
        ksuModuleKoState.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13);
        ksuModuleKoState.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        top.addView(ksuModuleKoState);
        LinearLayout.LayoutParams topLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        topLp.bottomMargin = dp(14);
        card.addView(top, topLp);

        LinearLayout r1 = new LinearLayout(this);
        r1.setOrientation(LinearLayout.HORIZONTAL);
        WellPair chPair = addWellPair(r1, "联动通道", pal.ok, 16, false, true);
        ksuLblChannel = chPair.label;
        ksuValChannel = chPair.value;
        WellPair cfgPair = addWellPair(r1, "模块配置", pal.text, 16, false, false);
        ksuLblConfig = cfgPair.label;
        ksuValConfig = cfgPair.value;
        LinearLayout.LayoutParams r1Lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        r1Lp.bottomMargin = dp(11);
        card.addView(r1, r1Lp);

        LinearLayout r2 = new LinearLayout(this);
        r2.setOrientation(LinearLayout.HORIZONTAL);
        ksuValBoost = addWell(r2, "充电加速", pal.ok, 16, false, true);
        ksuValFuse = addWell(r2, "防砖熔断", pal.ok, 16, false, false);
        card.addView(r2, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        return card;
    }

    private TextView addWell(LinearLayout parent, String label, int valColor,
                             float valSp, boolean mono, boolean isLeft) {
        return addWellPair(parent, label, valColor, valSp, mono, isLeft).value;
    }

    private WellPair addWellPair(LinearLayout parent, String label, int valColor,
                                 float valSp, boolean mono, boolean isLeft) {
        LinearLayout well = new LinearLayout(this);
        well.setOrientation(LinearLayout.VERTICAL);
        well.setPadding(dp(14), dp(12), dp(14), dp(12));
        well.setBackground(roundedBox(pal.well, pal.borderWell, 12, 1));

        TextView k = new TextView(this);
        k.setText(label);
        k.setTextColor(pal.textMuted);
        k.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13);
        well.addView(k);

        TextView v = new TextView(this);
        v.setText("--");
        v.setTextColor(valColor);
        v.setTextSize(TypedValue.COMPLEX_UNIT_SP, valSp);
        v.setTypeface(mono ? Typeface.MONOSPACE : Typeface.DEFAULT, Typeface.BOLD);
        LinearLayout.LayoutParams vLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        vLp.topMargin = dp(4);
        well.addView(v, vLp);

        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f);
        if (isLeft) lp.rightMargin = dp(6);
        else lp.leftMargin = dp(6);
        parent.addView(well, lp);
        return new WellPair(k, v);
    }

    private LinearLayout buildControlCard() {
        LinearLayout card = buildCard();

        LinearLayout top = new LinearLayout(this);
        top.setOrientation(LinearLayout.HORIZONTAL);
        top.setGravity(Gravity.CENTER_VERTICAL);
        top.addView(buildCardTitle("功率上限"),
                new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        wattVal = new TextView(this);
        wattVal.setText(selectedWatt + " W");
        wattVal.setTextColor(pal.accent);
        wattVal.setTextSize(TypedValue.COMPLEX_UNIT_SP, 21);
        wattVal.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        top.addView(wattVal);
        card.addView(top);

        // 33W / 45W / 55W segments
        LinearLayout segRow = new LinearLayout(this);
        segRow.setOrientation(LinearLayout.HORIZONTAL);
        LinearLayout.LayoutParams segRowLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        segRowLp.topMargin = dp(14);
        segRow.setLayoutParams(segRowLp);

        seg33 = buildSegBtn(33, 0, dp(5));
        seg45 = buildSegBtn(45, dp(5), dp(5));
        seg55 = buildSegBtn(55, dp(5), 0);
        segRow.addView(seg33);
        segRow.addView(seg45);
        segRow.addView(seg55);
        card.addView(segRow);

        // SeekBar 18..55
        wattSeek = new SeekBar(this);
        wattSeek.setMax(MAX_WATT - MIN_WATT);
        wattSeek.setProgress(selectedWatt - MIN_WATT);
        wattSeek.setProgressTintList(ColorStateList.valueOf(pal.accent));
        wattSeek.setThumbTintList(ColorStateList.valueOf(pal.accent));
        wattSeek.setProgressBackgroundTintList(ColorStateList.valueOf(pal.barBg));
        wattSeek.setOnSeekBarChangeListener(new WattSeekListener(this));
        LinearLayout.LayoutParams seekLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        seekLp.topMargin = dp(12);
        seekLp.bottomMargin = dp(12);
        card.addView(wattSeek, seekLp);

        // Apply + Restore buttons
        LinearLayout btnRow = new LinearLayout(this);
        btnRow.setOrientation(LinearLayout.HORIZONTAL);

        applyBtn = new TextView(this);
        applyBtn.setText("应用设置");
        applyBtn.setTextColor(Color.WHITE);
        applyBtn.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15);
        applyBtn.setTypeface(Typeface.DEFAULT_BOLD);
        applyBtn.setGravity(Gravity.CENTER);
        applyBtn.setBackground(roundedBox(pal.accent, pal.accent, 12, 1));
        applyBtn.setOnClickListener(v -> runMutation("apply", String.valueOf(selectedWatt), "已生效 " + selectedWatt + "W"));
        LinearLayout.LayoutParams applyLp = new LinearLayout.LayoutParams(0, dp(46), 1f);
        applyLp.rightMargin = dp(12);
        btnRow.addView(applyBtn, applyLp);

        disableBtn = new TextView(this);
        disableBtn.setText("还原原厂");
        disableBtn.setTextColor(pal.textSec);
        disableBtn.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15);
        disableBtn.setTypeface(Typeface.DEFAULT_BOLD);
        disableBtn.setGravity(Gravity.CENTER);
        disableBtn.setPadding(dp(20), 0, dp(20), 0);
        disableBtn.setBackground(roundedBox(pal.btnBg, pal.border, 12, 1));
        disableBtn.setOnClickListener(v -> runMutation("disable", "", "已还原原厂"));
        btnRow.addView(disableBtn, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, dp(46)));
        card.addView(btnRow);

        // Subtle divider
        View div = new View(this);
        div.setBackgroundColor(pal.border);
        LinearLayout.LayoutParams divLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(1));
        divLp.topMargin = dp(16);
        divLp.bottomMargin = dp(4);
        card.addView(div, divLp);

        // High-contrast native toggle rows
        TogglePair boostPair = addToggleRow(card, "充电加速", checked ->
                runMutation("set_boost", checked ? "1" : "0", checked ? "已开启充电加速" : "已关闭充电加速"));
        boostStateText = boostPair.stateText;
        boostSwitch = boostPair.toggle;

        TogglePair bootPair = addToggleRow(card, "开机自启", checked ->
                runMutation("set_autoboot", checked ? "1" : "0", checked ? "已开启开机自启" : "已关闭开机自启"));
        autoBootStateText = bootPair.stateText;
        autoBootSwitch = bootPair.toggle;

        return card;
    }

    private TextView buildSegBtn(int watt, int leftM, int rightM) {
        TextView b = new TextView(this);
        b.setText(watt + "W");
        b.setTextSize(TypedValue.COMPLEX_UNIT_SP, 16);
        b.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        b.setGravity(Gravity.CENTER);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, dp(46), 1f);
        lp.leftMargin = leftM;
        lp.rightMargin = rightM;
        b.setLayoutParams(lp);
        b.setOnClickListener(v -> {
            if (busy) return;
            userTouchedWatt = true;
            syncWattUi(watt);
        });
        return b;
    }

    private TogglePair addToggleRow(LinearLayout parent, String title, ToggleCallback cb) {
        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(40));
        lp.topMargin = dp(10);
        row.setLayoutParams(lp);

        LinearLayout left = new LinearLayout(this);
        left.setOrientation(LinearLayout.HORIZONTAL);
        left.setGravity(Gravity.CENTER_VERTICAL);

        TextView label = new TextView(this);
        label.setText(title);
        label.setTextColor(pal.text);
        label.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15);
        label.setTypeface(Typeface.DEFAULT_BOLD);
        left.addView(label);

        TextView stateTv = new TextView(this);
        stateTv.setText("--");
        stateTv.setTextColor(pal.textMuted);
        stateTv.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13);
        stateTv.setTypeface(Typeface.DEFAULT_BOLD);
        LinearLayout.LayoutParams stLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        stLp.leftMargin = dp(10);
        left.addView(stateTv, stLp);

        row.addView(left, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        NativeSwitch sw = new NativeSwitch(this, pal, dp(52), dp(30), dp(24), dp(3));
        View.OnClickListener toggleAction = v -> {
            if (busy) return;
            boolean next = !sw.isChecked();
            sw.setChecked(next);
            stateTv.setText(next ? "已开启" : "已关闭");
            stateTv.setTextColor(next ? pal.ok : pal.textMuted);
            cb.onToggle(next);
        };
        sw.setOnClickListener(toggleAction);
        row.setOnClickListener(toggleAction);
        row.addView(sw);

        parent.addView(row);
        return new TogglePair(stateTv, sw);
    }

    private LinearLayout buildLogCard(boolean wide) {
        LinearLayout card = buildCard();
        card.setPadding(dp(22), dp(18), dp(22), dp(18));

        LinearLayout top = new LinearLayout(this);
        top.setOrientation(LinearLayout.HORIZONTAL);
        top.setGravity(Gravity.CENTER_VERTICAL);
        top.addView(buildCardTitle("运行日志"),
                new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        copyBtn = new TextView(this);
        copyBtn.setText("复制");
        copyBtn.setTextColor(pal.accent);
        copyBtn.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
        copyBtn.setTypeface(Typeface.DEFAULT_BOLD);
        copyBtn.setPadding(dp(8), dp(2), dp(2), dp(2));
        copyBtn.setOnClickListener(v -> copyLogs());
        top.addView(copyBtn);
        card.addView(top);

        logScroll = new ScrollView(this);
        logScroll.setBackground(roundedBox(pal.termBg, pal.borderWell, 12, 1));
        logScroll.setPadding(dp(14), dp(12), dp(14), dp(12));
        logScroll.setOnTouchListener((v, ev) -> {
            if (ev.getAction() == MotionEvent.ACTION_DOWN || ev.getAction() == MotionEvent.ACTION_MOVE) {
                v.getParent().requestDisallowInterceptTouchEvent(true);
            }
            return false;
        });

        logOutput = new TextView(this);
        logOutput.setText(lastLogs);
        logOutput.setTextColor(pal.termText);
        logOutput.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f);
        logOutput.setTypeface(Typeface.MONOSPACE);
        logOutput.setLineSpacing(dp(4), 1.0f);
        logOutput.setTextIsSelectable(true);
        logScroll.addView(logOutput, new ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        LinearLayout.LayoutParams scrollLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, wide ? dp(158) : dp(168));
        scrollLp.topMargin = dp(12);
        card.addView(logScroll, scrollLp);
        return card;
    }

    private void syncWattUi(int w) {
        selectedWatt = Math.max(MIN_WATT, Math.min(MAX_WATT, w));
        if (wattVal != null) wattVal.setText(selectedWatt + " W");
        if (wattSeek != null && wattSeek.getProgress() != selectedWatt - MIN_WATT) {
            wattSeek.setProgress(selectedWatt - MIN_WATT);
        }
        styleSeg(seg33, selectedWatt == 33);
        styleSeg(seg45, selectedWatt == 45);
        styleSeg(seg55, selectedWatt == 55);
    }

    private void styleSeg(TextView seg, boolean active) {
        if (seg == null) return;
        if (active) {
            seg.setBackground(roundedBox(pal.accent, pal.accent, 12, 1));
            seg.setTextColor(Color.WHITE);
        } else {
            seg.setBackground(roundedBox(pal.well, pal.border, 12, 1));
            seg.setTextColor(pal.textSec);
        }
    }

    private void showFloatingToast(String type, String msg) {
        if (floatingToast == null || msg == null || msg.isEmpty()) return;
        mainHandler.removeCallbacks(hideToastTask);
        int tc = pal.text;
        int bg = pal.surface;
        int bd = pal.border;
        if ("ok".equals(type)) {
            tc = pal.ok; bg = pal.okSoft; bd = pal.okBorder;
        } else if ("warn".equals(type)) {
            tc = pal.warn; bg = pal.warnSoft; bd = pal.warnBorder;
        } else if ("err".equals(type)) {
            tc = pal.err; bg = pal.errSoft; bd = pal.errBorder;
        }
        floatingToast.animate().cancel();
        floatingToast.setText(msg);
        floatingToast.setTextColor(tc);
        floatingToast.setBackground(roundedBox(bg, bd, 999, 1));
        floatingToast.setVisibility(View.VISIBLE);
        floatingToast.setAlpha(0f);
        floatingToast.animate().alpha(1f).setDuration(140).start();
        mainHandler.postDelayed(hideToastTask, 2200L);
    }

    private void setBusy(boolean v) {
        busy = v;
        float alpha = v ? 0.55f : 1.0f;
        if (applyBtn != null) { applyBtn.setEnabled(!v); applyBtn.setAlpha(alpha); }
        if (disableBtn != null) { disableBtn.setEnabled(!v); disableBtn.setAlpha(alpha); }
        if (boostSwitch != null) { boostSwitch.setEnabled(!v); boostSwitch.setAlpha(alpha); }
        if (autoBootSwitch != null) { autoBootSwitch.setEnabled(!v); autoBootSwitch.setAlpha(alpha); }
        if (wattSeek != null) wattSeek.setEnabled(!v);
    }

    private void copyLogs() {
        ClipboardManager cm = (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
        if (cm != null) {
            cm.setPrimaryClip(ClipData.newPlainText("OPD2407-PPS", lastLogs));
            showFloatingToast("ok", "日志已复制");
        }
    }

    private static double parseDoubleOrNaN(String s) {
        if (s == null || s.isEmpty()) return Double.NaN;
        try {
            return Double.parseDouble(s);
        } catch (NumberFormatException e) {
            return Double.NaN;
        }
    }

    private static String formatProtocolLabel(String rawProto, boolean ppsIng, boolean charging) {
        if (ppsIng) return "PPS 快充";
        if (rawProto == null || rawProto.isEmpty() || "Unknown".equalsIgnoreCase(rawProto)) {
            return charging ? "标准充电" : "未接入充电器";
        }
        if ("PD_PPS".equalsIgnoreCase(rawProto) || "PPS".equalsIgnoreCase(rawProto)) return "PPS 快充";
        if ("PD".equalsIgnoreCase(rawProto)) return "PD 快充";
        if ("DCP".equalsIgnoreCase(rawProto)) return "DCP 充电";
        if ("SDP".equalsIgnoreCase(rawProto) || "CDP".equalsIgnoreCase(rawProto)) return "USB 充电";
        return rawProto;
    }

    private void renderStatus(Map<String, String> d, boolean viaDaemon) {
        boolean loaded = "1".equals(d.get("loaded"));
        boolean koOk = "1".equals(d.get("ko_supported"));
        boolean fuseTripped = "1".equals(d.get("fuse_tripped"));
        boolean boostOn = "1".equals(d.get("boost"));
        boolean autoStartOn = "1".equals(d.get("auto_start"));
        boolean boostLive = loaded && "1".equals(d.get("boost_param"))
                && ("1".equals(d.get("boost_active")) || boostOn);
        boolean ledFilterOk = "1".equals(d.get("led_filter_ok"));
        double activeW = parseDoubleOrNaN(d.get("active_w"));
        double configW = parseDoubleOrNaN(d.get("config_w"));
        int cfgWInt = !Double.isNaN(configW) ? (int) Math.round(configW) : selectedWatt;
        int actWInt = !Double.isNaN(activeW) ? (int) Math.round(activeW) : cfgWInt;

        String runMode = d.get("run_mode");
        String modVer = d.get("mod_version");
        String verTag = (modVer != null && !modVer.isEmpty()) ? (" · " + modVer) : "";
        String model = d.get("model");
        if (model == null || model.isEmpty()) model = "OPD2407";
        String kver = d.get("kver");
        String shortKver = (kver != null && !kver.isEmpty()) ? kver.split("-")[0] : "--";

        // 1. Header Link Mode Pill
        if (viaDaemon) {
            linkModeText.setText("KSU 免 Root 联动" + verTag);
            stylePill(linkModePill, linkModeDot, linkModeText, pal.ok, pal.okSoft, pal.okBorder);
        } else if ("ksu_linked".equals(runMode)) {
            linkModeText.setText("KSU Root 联动" + verTag);
            stylePill(linkModePill, linkModeDot, linkModeText, pal.ok, pal.okSoft, pal.okBorder);
        } else {
            linkModeText.setText("独立 Root 模式");
            stylePill(linkModePill, linkModeDot, linkModeText, pal.warn, pal.warnSoft, pal.warnBorder);
        }

        // 2. Hero Status Banner (big clear status - never tiny!)
        String koDesc = koOk ? ("内核 " + shortKver + " 已校验") : ("内核 " + shortKver + " 不匹配");
        heroSubStatus.setText(model + " · " + koDesc);

        if (!koOk) {
            heroMainStatus.setText("当前内核无匹配模块");
            heroBadgeBox.setBackground(roundedBox(pal.errSoft, pal.errBorder, 14, 1));
            heroBadgeDot.setBackground(circleDot(pal.err, 13));
            applyBtn.setEnabled(false);
            applyBtn.setAlpha(0.45f);
        } else if (loaded) {
            heroMainStatus.setText("PPS " + actWInt + "W 运行中");
            heroBadgeBox.setBackground(roundedBox(pal.okSoft, pal.okBorder, 14, 1));
            heroBadgeDot.setBackground(circleDot(pal.ok, 13));
            if (!busy) { applyBtn.setEnabled(true); applyBtn.setAlpha(1f); }
        } else {
            heroMainStatus.setText("原厂模式（模块未加载）");
            heroBadgeBox.setBackground(roundedBox(pal.warnSoft, pal.warnBorder, 14, 1));
            heroBadgeDot.setBackground(circleDot(pal.warn, 13));
            if (!busy) { applyBtn.setEnabled(true); applyBtn.setAlpha(1f); }
        }

        // Hero Tags: COOL_DOWN & LED_ON live status (handle kernel -EINVAL / -22 as stock)
        String cdVal = d.get("cooldown_val");
        String cdVoter = d.get("cooldown_voter");
        boolean cdValid = cdVal != null && !cdVal.isEmpty()
                && !cdVal.startsWith("-")
                && !"none".equalsIgnoreCase(cdVoter);
        boolean cdZero = "PPS_BOOST_VOTER".equals(cdVoter) || (boostLive && cdValid && "0".equals(cdVal));
        if (cdZero) {
            heroPillCooldown.setText("COOL_DOWN = 0");
            heroPillCooldown.setTextColor(pal.ok);
            heroPillCooldown.setBackground(roundedBox(pal.okSoft, pal.okBorder, 10, 1));
        } else if (cdValid) {
            heroPillCooldown.setText("温控挡位 " + cdVal);
            heroPillCooldown.setTextColor(pal.textSec);
            heroPillCooldown.setBackground(roundedBox(pal.well, pal.borderWell, 10, 1));
        } else {
            heroPillCooldown.setText("原厂温控");
            heroPillCooldown.setTextColor(pal.textMuted);
            heroPillCooldown.setBackground(roundedBox(pal.well, pal.borderWell, 10, 1));
        }

        if (loaded && boostLive && ledFilterOk) {
            heroPillLed.setText("亮屏不降流");
            heroPillLed.setTextColor(pal.accent);
            heroPillLed.setBackground(roundedBox(pal.accentSoft, pal.accentBorder, 10, 1));
        } else {
            heroPillLed.setText("原厂亮屏策略");
            heroPillLed.setTextColor(pal.textMuted);
            heroPillLed.setBackground(roundedBox(pal.well, pal.borderWell, 10, 1));
        }

        // 3. Dedicated KSU / Standalone Module Status Card (all real live data in 16sp Bold)
        boolean isKsuMode = viaDaemon || "ksu_linked".equals(runMode);
        ksuCardTitle.setText(isKsuMode ? "KSU 模块状态" : "模块运行状态");
        ksuLblChannel.setText(isKsuMode ? "联动通道" : "运行模式");
        ksuLblConfig.setText(isKsuMode ? "模块配置" : "运行配置");

        if (loaded) {
            ksuModuleKoState.setText("opd2407_pps_cpa.ko · 已加载");
            ksuModuleKoState.setTextColor(pal.ok);
        } else {
            ksuModuleKoState.setText("opd2407_pps_cpa.ko · 未加载");
            ksuModuleKoState.setTextColor(pal.warn);
        }

        if (viaDaemon) {
            ksuValChannel.setText("KSU 免 Root" + verTag);
            ksuValChannel.setTextColor(pal.ok);
        } else if ("ksu_linked".equals(runMode)) {
            ksuValChannel.setText("KSU Root" + verTag);
            ksuValChannel.setTextColor(pal.ok);
        } else {
            ksuValChannel.setText("独立 Root");
            ksuValChannel.setTextColor(pal.warn);
        }

        ksuValConfig.setText(cfgWInt + "W · " + (autoStartOn ? "开机自启" : "手动启用"));
        ksuValConfig.setTextColor(pal.text);

        if (loaded && boostLive) {
            ksuValBoost.setText(ledFilterOk ? "温控0 + 亮屏放行" : "温控0 已生效");
            ksuValBoost.setTextColor(pal.ok);
        } else if (boostOn) {
            ksuValBoost.setText("已预设（待加载）");
            ksuValBoost.setTextColor(pal.warn);
        } else {
            ksuValBoost.setText("原厂温控");
            ksuValBoost.setTextColor(pal.textMuted);
        }

        if (fuseTripped) {
            ksuValFuse.setText("已熔断停用");
            ksuValFuse.setTextColor(pal.err);
        } else {
            ksuValFuse.setText("正常待命");
            ksuValFuse.setTextColor(pal.ok);
        }

        // 4. Sync control card with KSU module config
        if (!userTouchedWatt && !Double.isNaN(configW)) {
            if (cfgWInt >= MIN_WATT && cfgWInt <= MAX_WATT) {
                syncWattUi(cfgWInt);
            }
        }
        boostSwitch.setChecked(boostOn);
        boostStateText.setText(boostOn ? "已开启" : "已关闭");
        boostStateText.setTextColor(boostOn ? pal.ok : pal.textMuted);

        autoBootSwitch.setChecked(autoStartOn);
        autoBootStateText.setText(autoStartOn ? "已开启" : "已关闭");
        autoBootStateText.setTextColor(autoStartOn ? pal.ok : pal.textMuted);

        // 5. Power telemetry
        double rUsbV = parseDoubleOrNaN(d.get("usb_v"));
        double rUsbI = parseDoubleOrNaN(d.get("usb_i"));
        double usbV = !Double.isNaN(rUsbV) ? (rUsbV > 100000 ? rUsbV / 1e6 : rUsbV / 1e3) : Double.NaN;
        double usbA = !Double.isNaN(rUsbI) ? (Math.abs(rUsbI) > 20000 ? Math.abs(rUsbI) / 1e6 : Math.abs(rUsbI) / 1e3) : Double.NaN;

        double rBattV = parseDoubleOrNaN(d.get("batt_v"));
        double battV = !Double.isNaN(rBattV) ? (rBattV > 20000 ? rBattV / 1e6 : rBattV / 1e3) : Double.NaN;
        double rBattI = parseDoubleOrNaN(d.get("batt_i"));
        double battMa = !Double.isNaN(rBattI) ? (Math.abs(rBattI) > 50000 ? rBattI / 1e3 : rBattI) : Double.NaN;
        double t10 = parseDoubleOrNaN(d.get("temp_x10"));

        boolean charging = (!Double.isNaN(battMa) && battMa < -50) || (!Double.isNaN(usbV) && usbV > 4.0);
        double pW = Double.NaN;
        String viStr = "0.00 V · 0.00 A";
        if (!Double.isNaN(usbV) && !Double.isNaN(usbA) && usbA > 0.05) {
            pW = Math.abs(usbV * usbA);
            viStr = String.format(Locale.US, "%.2f V · %.2f A", usbV, usbA);
        } else if (!Double.isNaN(battV) && !Double.isNaN(battMa) && battMa < -50) {
            double battA = Math.abs(battMa) / 1000.0;
            pW = battV * battA;
            if (!Double.isNaN(usbV) && usbV > 4.0) {
                viStr = String.format(Locale.US, "%.2f V · %.2f A", usbV, pW / usbV);
            } else {
                viStr = String.format(Locale.US, "%.2f V · %.2f A", battV, battA);
            }
        } else if (!Double.isNaN(usbV) && usbV > 0.1) {
            pW = 0.0;
            viStr = String.format(Locale.US, "%.2f V · 0.00 A", usbV);
        }

        if (!Double.isNaN(pW)) {
            powerVal.setText(String.format(Locale.US, "%.1f", pW));
            powerVi.setText(viStr);
            int prog = (int) Math.max(0, Math.min(550, Math.round(pW * 10.0)));
            powerBar.setProgress(prog);
        } else {
            powerVal.setText("0.0");
            powerVi.setText("未充电");
            powerBar.setProgress(0);
        }

        String ppsIngVal = d.get("ppschg_ing");
        boolean ppsIng = "1".equals(ppsIngVal) || "2".equals(ppsIngVal);
        String protoLabel = formatProtocolLabel(d.get("usb_proto"), ppsIng, charging);
        protoText.setText(protoLabel);
        if (ppsIng) {
            stylePill(protoChip, protoDot, protoText, pal.accent, pal.accentSoft, pal.accentBorder);
        } else if (charging) {
            stylePill(protoChip, protoDot, protoText, pal.ok, pal.okSoft, pal.okBorder);
        } else {
            stylePill(protoChip, protoDot, protoText, pal.textMuted, pal.well, pal.borderWell);
        }

        String soc = d.get("soc");
        battSoc.setText((soc != null && !soc.isEmpty()) ? (soc + "%") : "--");
        battTemp.setText(!Double.isNaN(t10) ? String.format(Locale.US, "%.1f °C", t10 / 10.0) : "--");
        battVolt.setText(!Double.isNaN(battV) ? String.format(Locale.US, "%.3f V", battV) : "--");
        if (!Double.isNaN(battMa)) {
            String sign = battMa < 0 ? "+" : "-";
            battCurr.setText(String.format(Locale.US, "%s%.2f A", sign, Math.abs(battMa) / 1000.0));
            battCurr.setTextColor(battMa < 0 ? pal.ok : pal.text);
        } else {
            battCurr.setText("--");
        }
    }

    private void fetchStatus(boolean silent) {
        final Context appCtx = getApplicationContext();
        final long mySeq = stateSeq.get();
        executor.execute(() -> {
            if (mySeq != stateSeq.get()) return;
            RootShell.Result res = RootShell.callCtl(appCtx, "status", "");
            mainHandler.post(() -> {
                if (isFinishing() || isDestroyed()) return;
                if (mySeq != stateSeq.get()) return;
                if (res.code == RootShell.ERR_ROOT_DENIED) {
                    linkModeText.setText("未联动 / 未授权");
                    stylePill(linkModePill, linkModeDot, linkModeText, pal.err, pal.errSoft, pal.errBorder);
                    heroMainStatus.setText("未检测到 KSU 模块且无 Root 权限");
                    heroSubStatus.setText("刷入 KSU 模块即可免 Root 联动，或单独授权本应用 Root");
                    heroBadgeBox.setBackground(roundedBox(pal.errSoft, pal.errBorder, 14, 1));
                    heroBadgeDot.setBackground(circleDot(pal.err, 13));
                    if (!silent) {
                        showFloatingToast("err", "未连接 KSU 模块且无 Root 权限");
                    }
                    return;
                }
                if (res.code != 0) {
                    if (!silent) {
                        showFloatingToast("err", res.stderr.isEmpty() ? ("读取失败 (rc=" + res.code + ")") : res.stderr.trim());
                    }
                    return;
                }
                Map<String, String> data = RootShell.parseKv(res.stdout);
                lastStatus = data;
                lastViaDaemon = res.viaDaemon;
                renderStatus(data, res.viaDaemon);
            });
        });
    }

    private void fetchLogs() {
        final Context appCtx = getApplicationContext();
        executor.execute(() -> {
            RootShell.Result res = RootShell.callCtl(appCtx, "logs", "");
            mainHandler.post(() -> {
                if (isFinishing() || isDestroyed()) return;
                applyLogResult(res);
            });
        });
    }

    private void applyLogResult(RootShell.Result res) {
        if (res == null) return;
        if (res.code == RootShell.ERR_ROOT_DENIED) {
            lastLogs = res.stderr.isEmpty() ? "未连接 KSU 模块且无 Root 权限" : res.stderr.trim();
        } else {
            String txt = !res.stdout.trim().isEmpty() ? res.stdout.trim() : res.stderr.trim();
            lastLogs = txt.isEmpty() ? "--" : txt;
        }
        if (logOutput != null) {
            logOutput.setText(lastLogs);
            logScroll.post(() -> logScroll.fullScroll(View.FOCUS_DOWN));
        }
    }

    private void runMutation(String action, String arg, String fallbackOk) {
        if (busy) return;
        setBusy(true);
        mainHandler.removeCallbacks(pollTask);
        final long mySeq = stateSeq.incrementAndGet();
        final Context appCtx = getApplicationContext();
        executor.execute(() -> {
            // Run mutation + fresh status + fresh logs atomically in the same turn
            RootShell.Result res = RootShell.callCtl(appCtx, action, arg);
            RootShell.Result stRes = RootShell.callCtl(appCtx, "status", "");
            RootShell.Result logRes = RootShell.callCtl(appCtx, "logs", "");
            mainHandler.post(() -> {
                if (isFinishing() || isDestroyed()) return;
                setBusy(false);
                String out = res.stdout.trim();
                String err = res.stderr.trim();
                if (res.code == 0) {
                    userTouchedWatt = false;
                    showFloatingToast("ok", !out.isEmpty() ? out : fallbackOk);
                } else {
                    String msg = !err.isEmpty() ? err : (!out.isEmpty() ? out : ("失败 (rc=" + res.code + ")"));
                    showFloatingToast("err", msg);
                }
                if (mySeq == stateSeq.get() && stRes != null && stRes.code == 0) {
                    Map<String, String> data = RootShell.parseKv(stRes.stdout);
                    lastStatus = data;
                    lastViaDaemon = stRes.viaDaemon;
                    renderStatus(data, stRes.viaDaemon);
                }
                applyLogResult(logRes);
                schedulePoll();
            });
        });
    }

    private interface ToggleCallback {
        void onToggle(boolean checked);
    }

    private static final class WellPair {
        final TextView label;
        final TextView value;

        WellPair(TextView label, TextView value) {
            this.label = label;
            this.value = value;
        }
    }

    private static final class TogglePair {
        final TextView stateText;
        final NativeSwitch toggle;

        TogglePair(TextView stateText, NativeSwitch toggle) {
            this.stateText = stateText;
            this.toggle = toggle;
        }
    }

    private static final class NativeSwitch extends FrameLayout {
        private final ThemePalette pal;
        private final View thumb;
        private final int trackW;
        private final int trackH;
        private final int thumbSize;
        private final int pad;
        private boolean checked = false;

        NativeSwitch(Context ctx, ThemePalette pal, int trackW, int trackH, int thumbSize, int pad) {
            super(ctx);
            this.pal = pal;
            this.trackW = trackW;
            this.trackH = trackH;
            this.thumbSize = thumbSize;
            this.pad = pad;
            setLayoutParams(new LinearLayout.LayoutParams(trackW, trackH));
            setPadding(pad, pad, pad, pad);

            thumb = new View(ctx);
            GradientDrawable thumbBg = new GradientDrawable();
            thumbBg.setShape(GradientDrawable.OVAL);
            thumbBg.setColor(Color.WHITE);
            thumb.setBackground(thumbBg);
            thumb.setElevation(4f);
            addView(thumb, new FrameLayout.LayoutParams(thumbSize, thumbSize, Gravity.START | Gravity.CENTER_VERTICAL));
            render();
        }

        boolean isChecked() {
            return checked;
        }

        void setChecked(boolean v) {
            checked = v;
            render();
        }

        private void render() {
            GradientDrawable track = new GradientDrawable();
            track.setColor(checked ? pal.okSolid : pal.barBg);
            track.setCornerRadius(trackH / 2f);
            setBackground(track);

            FrameLayout.LayoutParams lp = (FrameLayout.LayoutParams) thumb.getLayoutParams();
            lp.gravity = (checked ? Gravity.END : Gravity.START) | Gravity.CENTER_VERTICAL;
            thumb.setLayoutParams(lp);
            thumb.requestLayout();
            invalidate();
        }
    }

    private static final class WattSeekListener implements SeekBar.OnSeekBarChangeListener {
        private final MainActivity activity;

        WattSeekListener(MainActivity activity) {
            this.activity = activity;
        }

        @Override
        public void onProgressChanged(SeekBar seekBar, int progress, boolean fromUser) {
            if (fromUser) {
                activity.userTouchedWatt = true;
                activity.syncWattUi(MIN_WATT + progress);
            }
        }

        @Override
        public void onStartTrackingTouch(SeekBar seekBar) {}

        @Override
        public void onStopTrackingTouch(SeekBar seekBar) {}
    }
}
