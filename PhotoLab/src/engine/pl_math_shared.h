#ifndef PL_MATH_SHARED_H
#define PL_MATH_SHARED_H

#ifdef __OPENCL_VERSION__
  #define PL_INLINE inline
  #define PL_MAX(a, b) max((a), (b))
  #define PL_MIN(a, b) min((a), (b))
  #define PL_CLAMP(v, lo, hi) clamp((v), (lo), (hi))
  #define PL_POW(a, b) pow((a), (b))
  #define PL_LOG2(x) log2((x))
  #define PL_FABS(x) fabs((x))
#else
  #define PL_INLINE static inline
  #define PL_MAX(a, b) fmaxf((a), (b))
  #define PL_MIN(a, b) fminf((a), (b))
  #define PL_CLAMP(v, lo, hi) ((v) < (lo) ? (lo) : ((v) > (hi) ? (hi) : (v)))
  #define PL_POW(a, b) powf((a), (b))
  #define PL_LOG2(x) log2f((x))
  #define PL_FABS(x) fabsf((x))
#endif

PL_INLINE float pl_agx_curve_shared(float x, float pivot_x, float pivot_y, float slope, float shoulder) {
    if (x <= 0.0f) return 0.0f;
    if (x >= 1.0f) return 1.0f;
    if (x <= pivot_x) {
        float u = x / PL_MAX(pivot_x, 1e-5f);
        float p = slope * pivot_x / PL_MAX(pivot_y, 1e-5f);
        return pivot_y * PL_POW(u, PL_CLAMP(p, 0.35f, 3.8f));
    } else {
        float u = (1.0f - x) / PL_MAX(1.0f - pivot_x, 1e-5f);
        float base_p = slope * (1.0f - pivot_x) / PL_MAX(1.0f - pivot_y, 1e-5f);
        float sh_gain = 0.48f + shoulder * 0.65f;
        float p = PL_CLAMP(base_p * sh_gain, 0.35f, 4.2f);
        return 1.0f - (1.0f - pivot_y) * PL_POW(u, p);
    }
}

PL_INLINE void pl_eval_tone_pixel_shared(
    float *io_r, float *io_g, float *io_b, float mw,
    int exp_on, float exp_mul, float exp_black, float exp_hi, float exp_sh,
    int agx_on, float agx_con, float agx_w_ev, float agx_b_ev, float agx_punch, float agx_sh,
    int cb_on, float cb_vib, float cb_sat, float cb_sh_w, float cb_hi_w)
{
    float r = *io_r, g = *io_g, b = *io_b;
    if (exp_on) {
        float er = PL_MAX(0.0f, (r - exp_black) * exp_mul);
        float eg = PL_MAX(0.0f, (g - exp_black) * exp_mul);
        float eb = PL_MAX(0.0f, (b - exp_black) * exp_mul);
        float el = 0.2126f * er + 0.7152f * eg + 0.0722f * eb;
        float ht = PL_CLAMP((el - 0.25f) / 1.75f, 0.0f, 1.0f);
        float hi_w = ht * ht * (3.0f - 2.0f * ht);
        float st = PL_CLAMP((0.42f - el) / 0.42f, 0.0f, 1.0f);
        float sh_w = st * st * (3.0f - 2.0f * st);
        float adj = PL_POW(2.0f, exp_hi * hi_w * 1.15f + exp_sh * sh_w * 1.15f);
        er *= adj; eg *= adj; eb *= adj;
        r = r * (1.0f - mw) + er * mw;
        g = g * (1.0f - mw) + eg * mw;
        b = b * (1.0f - mw) + eb * mw;
    }
    if (agx_on) {
        /* Plynula komprese mimo-gamutovych zapornych slozek smerem k luminanci (brani mapam pri Black Relative EV) */
        float ir = r, ig = g, ib = b;
        float min_c = PL_MIN(ir, PL_MIN(ig, ib));
        if (min_c < 0.0f) {
            float lum = 0.2126f * ir + 0.7152f * ig + 0.0722f * ib;
            float safe_lum = PL_MAX(lum, 1e-5f);
            float t = PL_CLAMP(safe_lum / (safe_lum - min_c), 0.0f, 1.0f);
            ir = PL_MAX(0.0f, lum + (ir - lum) * t);
            ig = PL_MAX(0.0f, lum + (ig - lum) * t);
            ib = PL_MAX(0.0f, lum + (ib - lum) * t);
        }
        float ar_in = 0.842479f * ir + 0.078433f * ig + 0.079223f * ib;
        float ag_in = 0.042328f * ir + 0.878468f * ig + 0.079166f * ib;
        float ab_in = 0.042375f * ir + 0.078433f * ig + 0.879142f * ib;
        float span = PL_MAX(agx_w_ev - agx_b_ev, 1.0f);
        float pivot_x = PL_CLAMP((0.0f - agx_b_ev) / span, 0.1f, 0.9f);
        float slope = 1.65f * agx_con;
        float cr = (ar_in <= 1e-7f) ? 0.0f : pl_agx_curve_shared(PL_CLAMP((PL_LOG2(ar_in / 0.18f) - agx_b_ev) / span, 0.0f, 1.0f), pivot_x, 0.18f, slope, agx_sh);
        float cg = (ag_in <= 1e-7f) ? 0.0f : pl_agx_curve_shared(PL_CLAMP((PL_LOG2(ag_in / 0.18f) - agx_b_ev) / span, 0.0f, 1.0f), pivot_x, 0.18f, slope, agx_sh);
        float cb = (ab_in <= 1e-7f) ? 0.0f : pl_agx_curve_shared(PL_CLAMP((PL_LOG2(ab_in / 0.18f) - agx_b_ev) / span, 0.0f, 1.0f), pivot_x, 0.18f, slope, agx_sh);
        float or_ =  1.196879f * cr - 0.098020f * cg - 0.099029f * cb;
        float og_ = -0.052896f * cr + 1.151903f * cg - 0.098961f * cb;
        float ob_ = -0.052971f * cr - 0.098043f * cg + 1.151073f * cb;
        float al = 0.2126f * or_ + 0.7152f * og_ + 0.0722f * ob_;
        float sat = PL_CLAMP(1.0f + agx_punch * 0.45f, 0.0f, 2.0f);
        float ar = PL_CLAMP(al + (or_ - al) * sat, 0.0f, 1.0f);
        float ag = PL_CLAMP(al + (og_ - al) * sat, 0.0f, 1.0f);
        float ab = PL_CLAMP(al + (ob_ - al) * sat, 0.0f, 1.0f);
        r = r * (1.0f - mw) + ar * mw;
        g = g * (1.0f - mw) + ag * mw;
        b = b * (1.0f - mw) + ab * mw;
    }
    if (cb_on) {
        float cr = r, cg = g, cb = b;
        float luma = 0.2126f * cr + 0.7152f * cg + 0.0722f * cb;
        float mx = PL_MAX(cr, PL_MAX(cg, cb));
        float mn = PL_MIN(cr, PL_MIN(cg, cb));
        float cur_sat = (mx > 1e-5f) ? ((mx - mn) / mx) : 0.0f;
        float vib_w = 1.0f - PL_CLAMP(cur_sat * 1.4f, 0.0f, 1.0f);
        float sat_mul = PL_MAX(0.0f, 1.0f + cb_sat + cb_vib * vib_w);
        cr = luma + (cr - luma) * sat_mul;
        cg = luma + (cg - luma) * sat_mul;
        cb = luma + (cb - luma) * sat_mul;
        /* Perceptuální jas p_luma = sqrt(luma): 0.45 odpovida stredni sede v linearnim prostoru */
        float p_luma = PL_POW(PL_MAX(luma, 0.0f), 0.5f);
        float sh_t = PL_CLAMP((0.46f - p_luma) / 0.46f, 0.0f, 1.0f);
        float sh_m = sh_t * sh_t * (3.0f - 2.0f * sh_t);
        float hi_t = PL_CLAMP((p_luma - 0.46f) / 0.54f, 0.0f, 1.0f);
        float hi_m = hi_t * hi_t * (3.0f - 2.0f * hi_t);
        /* Ve stinech tlumime absolutni posun umerne jasu (brani prekricenym stinum), ve svetlech pridame plny zaber */
        float sh_shift = cb_sh_w * sh_m * (0.010f + 0.078f * p_luma);
        float hi_shift = cb_hi_w * hi_m * 0.145f * (1.0f - 0.35f * hi_t * hi_t);
        float shift = sh_shift + hi_shift;
        cr = PL_MAX(0.0f, cr + shift);
        cg = PL_MAX(0.0f, cg + shift * 0.22f);
        cb = PL_MAX(0.0f, cb - shift);
        float nl = 0.2126f * cr + 0.7152f * cg + 0.0722f * cb;
        if (nl > 1e-6f) {
            float lc = luma / nl;
            cr *= lc; cg *= lc; cb *= lc;
        }
        cr = PL_CLAMP(cr, 0.0f, 1.0f);
        cg = PL_CLAMP(cg, 0.0f, 1.0f);
        cb = PL_CLAMP(cb, 0.0f, 1.0f);
        r = r * (1.0f - mw) + cr * mw;
        g = g * (1.0f - mw) + cg * mw;
        b = b * (1.0f - mw) + cb * mw;
    }
    *io_r = r; *io_g = g; *io_b = b;
}

#endif
