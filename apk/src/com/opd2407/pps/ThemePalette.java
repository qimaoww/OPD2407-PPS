package com.opd2407.pps;

import android.graphics.Color;

public final class ThemePalette {
    public final boolean dark;
    public final int bg;
    public final int surface;
    public final int well;
    public final int border;
    public final int borderWell;
    public final int text;
    public final int textSec;
    public final int textMuted;
    public final int accent;
    public final int accentSoft;
    public final int accentBorder;
    public final int ok;
    public final int okSolid;
    public final int okSoft;
    public final int okBorder;
    public final int warn;
    public final int warnSoft;
    public final int warnBorder;
    public final int err;
    public final int errSoft;
    public final int errBorder;
    public final int barBg;
    public final int btnBg;
    public final int termBg;
    public final int termText;

    private ThemePalette(
            boolean dark,
            String bg, String surface, String well,
            String border, String borderWell,
            String text, String textSec, String textMuted,
            String accent, String accentSoft, String accentBorder,
            String ok, String okSolid, String okSoft, String okBorder,
            String warn, String warnSoft, String warnBorder,
            String err, String errSoft, String errBorder,
            String barBg, String btnBg, String termBg, String termText
    ) {
        this.dark = dark;
        this.bg = Color.parseColor(bg);
        this.surface = Color.parseColor(surface);
        this.well = Color.parseColor(well);
        this.border = Color.parseColor(border);
        this.borderWell = Color.parseColor(borderWell);
        this.text = Color.parseColor(text);
        this.textSec = Color.parseColor(textSec);
        this.textMuted = Color.parseColor(textMuted);
        this.accent = Color.parseColor(accent);
        this.accentSoft = Color.parseColor(accentSoft);
        this.accentBorder = Color.parseColor(accentBorder);
        this.ok = Color.parseColor(ok);
        this.okSolid = Color.parseColor(okSolid);
        this.okSoft = Color.parseColor(okSoft);
        this.okBorder = Color.parseColor(okBorder);
        this.warn = Color.parseColor(warn);
        this.warnSoft = Color.parseColor(warnSoft);
        this.warnBorder = Color.parseColor(warnBorder);
        this.err = Color.parseColor(err);
        this.errSoft = Color.parseColor(errSoft);
        this.errBorder = Color.parseColor(errBorder);
        this.barBg = Color.parseColor(barBg);
        this.btnBg = Color.parseColor(btnBg);
        this.termBg = Color.parseColor(termBg);
        this.termText = Color.parseColor(termText);
    }

    public static ThemePalette of(boolean dark) {
        if (dark) {
            return new ThemePalette(
                    true,
                    "#0B0E14", "#141923", "#1B2230",
                    "#263042", "#2B364A",
                    "#F8FAFC", "#CBD5E1", "#94A3B8",
                    "#F43F5E", "#2D1520", "#7F1D3A",
                    "#34D399", "#10B981", "#0D2B24", "#1B5E4B",
                    "#FBBF24", "#2B2110", "#5C4418",
                    "#F87171", "#2B1418", "#5C232A",
                    "#242E40", "#1E2636", "#0D1119", "#CBD5E1"
            );
        }
        return new ThemePalette(
                false,
                "#F4F6F9", "#FFFFFF", "#F7F9FC",
                "#E2E8F0", "#E8EEF5",
                "#0F172A", "#334155", "#64748B",
                "#E11D48", "#FFF1F2", "#FECDD3",
                "#059669", "#10B981", "#ECFDF5", "#A7F3D0",
                "#D97706", "#FFFBEB", "#FDE68A",
                "#DC2626", "#FEF2F2", "#FECACA",
                "#E2E8F0", "#F1F5F9", "#F8FAFC", "#334155"
        );
    }
}
