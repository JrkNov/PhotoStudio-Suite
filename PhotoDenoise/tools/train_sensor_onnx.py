#!/usr/bin/env python3
"""
PhotoDenoise - Profi Multi-Shot Sensor Calibration & Multi-Scale NAFNet Trainer
  - Per-ISO Dark Frame banding & read-noise model
  - Multi-frame ISO 100 Burst-Stacking (ultra-cisty Ground Truth)
  - Robustni kompenzace ustrelene expozice (+/- 1.5 EV)
  - Lokalni zarovnani trenovacich vyrezu + Shift-Invariant & FFT Spectral Loss
  - 100% kompatibilni ONNX pro GPU (CUDA) i CPU (OpenMP) v PhotoDenoise i PhotoLab
"""

import sys
import os
import json
import math
import random
import argparse
import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F
from torch.utils.data import Dataset, DataLoader
import rawpy


def load_pdcal_json(pdcal_path):
    if not pdcal_path or not os.path.isfile(pdcal_path):
        return {}
    try:
        with open(pdcal_path, "r", encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return {}


def extract_bayer_calibrated(raw_path):
    with rawpy.imread(raw_path) as raw:
        vis = raw.raw_image_visible.astype(np.float32)
        h, w = vis.shape
        h -= h % 2
        w -= w % 2
        vis = vis[:h, :w].copy()

        desc = raw.color_desc.decode("ascii", errors="ignore")
        pat = raw.raw_pattern
        bl_arr = getattr(raw, "black_level_per_channel", [2048, 2048, 2048, 2048])
        white = float(getattr(raw, "white_level", 16383.0))

        wb_raw = getattr(raw, "camera_whitebalance", [2.0, 1.0, 1.5, 1.0])
        g_wb = float(wb_raw[1]) if wb_raw[1] > 0 else 1.0
        wb_rgb = [
            float(np.clip(float(wb_raw[0]) / g_wb if wb_raw[0] > 0 else 1.8, 0.5, 4.0)),
            1.0,
            float(np.clip(float(wb_raw[2]) / g_wb if wb_raw[2] > 0 else 1.5, 0.5, 4.0)),
        ]

        r_off = g1_off = g2_off = b_off = (0, 0)
        greens = []
        for dy in range(2):
            for dx in range(2):
                c_idx = int(pat[dy, dx])
                ch = desc[c_idx]
                bl = float(bl_arr[c_idx]) if c_idx < len(bl_arr) else float(bl_arr[0])
                scale = max(white - bl, 1.0)
                sub = (vis[dy::2, dx::2] - bl) / scale
                if ch == "R":
                    r_off = (dy, dx)
                    sub = sub * wb_rgb[0]
                elif ch == "B":
                    b_off = (dy, dx)
                    sub = sub * wb_rgb[2]
                else:
                    greens.append((dy, dx))
                vis[dy::2, dx::2] = np.clip(sub, -0.05, 1.5)

        if len(greens) >= 2:
            g1_off, g2_off = greens[0], greens[1]
        elif len(greens) == 1:
            g1_off = g2_off = greens[0]

        iso = float(getattr(getattr(raw, "other", None), "iso_speed", 100.0))
    return vis, (r_off, g1_off, g2_off, b_off), wb_rgb, iso


def build_1x1_wb_input(bayer_wb, offsets, sigma_map):
    h, w = bayer_wb.shape
    r_off, g1_off, g2_off, b_off = offsets
    m_r = np.zeros((h, w), dtype=np.float32)
    m_g1 = np.zeros((h, w), dtype=np.float32)
    m_g2 = np.zeros((h, w), dtype=np.float32)
    m_b = np.zeros((h, w), dtype=np.float32)
    m_r[r_off[0]::2, r_off[1]::2] = bayer_wb[r_off[0]::2, r_off[1]::2]
    m_g1[g1_off[0]::2, g1_off[1]::2] = bayer_wb[g1_off[0]::2, g1_off[1]::2]
    m_g2[g2_off[0]::2, g2_off[1]::2] = bayer_wb[g2_off[0]::2, g2_off[1]::2]
    m_b[b_off[0]::2, b_off[1]::2] = bayer_wb[b_off[0]::2, b_off[1]::2]
    g_sparse = m_g1 + m_g2
    return np.stack([g_sparse, m_r, m_g1, m_g2, m_b, sigma_map], axis=0).astype(np.float32)


def compute_sigma_map_json(bayer_wb, offsets, pdcal, iso):
    r_off, g1_off, g2_off, b_off = offsets
    rn_base = float(pdcal.get("read_noise_base", 0.0004))
    rn_slope = float(pdcal.get("read_noise_iso_slope", 0.00008))
    slopes = pdcal.get("shot_noise_slope", [0.00012, 0.00008, 0.00012])
    if not isinstance(slopes, list) or len(slopes) < 3:
        slopes = [0.00012, 0.00008, 0.00012]
    iso_ratio = max(iso / 100.0, 0.25)
    h, w = bayer_wb.shape
    sig = np.zeros((h, w), dtype=np.float32)
    for (dy, dx), sg in [(r_off, slopes[0]), (g1_off, slopes[1]), (g2_off, slopes[1]), (b_off, slopes[2])]:
        sub = np.maximum(bayer_wb[dy::2, dx::2], 0.0)
        var = abs(rn_base) + abs(rn_slope) * iso_ratio + abs(float(sg)) * iso_ratio * sub
        sig[dy::2, dx::2] = np.sqrt(np.maximum(var, 1e-10))
    return np.clip(sig * 10.0, 0.0, 1.5).astype(np.float32)


def find_even_shift(ref_1ch, mov_1ch, win_sz=512):
    h, w = ref_1ch.shape
    cy, cx = h // 2, w // 2
    sz = min(win_sz, h // 2, w // 2)
    c_crop = ref_1ch[cy - sz:cy + sz, cx - sz:cx + sz]
    n_crop = mov_1ch[cy - sz:cy + sz, cx - sz:cx + sz]
    f1 = np.fft.rfft2((c_crop - c_crop.mean()) / (c_crop.std() + 1e-6))
    f2 = np.fft.rfft2((n_crop - n_crop.mean()) / (n_crop.std() + 1e-6))
    cc = np.fft.irfft2(f1 * np.conj(f2))
    py, px = np.unravel_index(np.argmax(cc), cc.shape)
    if py > cc.shape[0] // 2:
        py -= cc.shape[0]
    if px > cc.shape[1] // 2:
        px -= cc.shape[1]
    return int(round(py / 2.0)) * 2, int(round(px / 2.0)) * 2


def match_exposure_robust(clean_arr, noisy_arr):
    """Kompenzuje odchylku expozice +/- 1.5 EV (0.35x az 2.85x) podle neprepalenych tonu."""
    mask = (clean_arr > 0.015) & (clean_arr < 0.72) & (noisy_arr > 0.005) & (noisy_arr < 0.85)
    if np.count_nonzero(mask) < 500:
        ratio = float(np.median(np.maximum(clean_arr, 1e-4)) / np.median(np.maximum(noisy_arr, 1e-4)))
    else:
        ratio = float(np.median(clean_arr[mask] / np.maximum(noisy_arr[mask], 1e-4)))
    ratio = float(np.clip(ratio, 0.35, 2.85))
    return np.clip(noisy_arr * ratio, -0.05, 1.5), ratio


def align_and_stack_clean_burst(clean_paths):
    """Zarovna a zprimeruje N snimku ISO 100 do jednoho ultra-cisteho Ground Truth."""
    base_wb, offsets, _, _ = extract_bayer_calibrated(clean_paths[0])
    if len(clean_paths) == 1:
        return base_wb, offsets
    h, w = base_wb.shape
    stack = [base_wb]
    for p in clean_paths[1:]:
        wb, _, _, _ = extract_bayer_calibrated(p)
        if wb.shape != (h, w):
            continue
        dy, dx = find_even_shift(base_wb, wb)
        if abs(dy) > 48 or abs(dx) > 48:
            continue
        shifted = np.roll(np.roll(wb, dy, axis=0), dx, axis=1)
        shifted, _ = match_exposure_robust(base_wb, shifted)
        stack.append(shifted)
    if len(stack) >= 3:
        clean_gt = np.median(np.stack(stack, axis=0), axis=0).astype(np.float32)
    else:
        clean_gt = np.mean(np.stack(stack, axis=0), axis=0).astype(np.float32)
    return clean_gt, offsets


class NAFBlock(nn.Module):
    def __init__(self, c):
        super().__init__()
        self.norm1 = nn.GroupNorm(1, c)
        self.conv1 = nn.Conv2d(c, c * 2, 1, bias=True)
        self.dwconv = nn.Conv2d(c * 2, c * 2, 3, padding=1, groups=c * 2, bias=True)
        self.sca = nn.Sequential(nn.AdaptiveAvgPool2d(1), nn.Conv2d(c, c, 1, bias=True))
        self.conv2 = nn.Conv2d(c, c, 1, bias=True)
        self.norm2 = nn.GroupNorm(1, c)
        self.ffn1 = nn.Conv2d(c, c * 2, 1, bias=True)
        self.ffn2 = nn.Conv2d(c, c, 1, bias=True)
        self.beta = nn.Parameter(torch.zeros((1, c, 1, 1)))
        self.gamma = nn.Parameter(torch.zeros((1, c, 1, 1)))

    def forward(self, x):
        y = self.dwconv(self.conv1(self.norm1(x)))
        y1, y2 = y.chunk(2, dim=1)
        y = y1 * y2
        y = y * self.sca(y)
        x = x + self.conv2(y) * self.beta
        y = self.ffn1(self.norm2(x))
        y1, y2 = y.chunk(2, dim=1)
        return x + self.ffn2(y1 * y2) * self.gamma


class BayerFullResUNet(nn.Module):
    def __init__(self, base_ch=32):
        super().__init__()
        c1, c2, c3 = base_ch, base_ch * 2, base_ch * 4
        self.intro = nn.Conv2d(6, c1, 3, padding=1, bias=True)
        self.enc1 = nn.Sequential(NAFBlock(c1), NAFBlock(c1))
        self.down1 = nn.Conv2d(c1, c2, 2, stride=2, bias=True)
        self.enc2 = nn.Sequential(NAFBlock(c2), NAFBlock(c2))
        self.down2 = nn.Conv2d(c2, c3, 2, stride=2, bias=True)
        self.mid = nn.Sequential(NAFBlock(c3), NAFBlock(c3), NAFBlock(c3))
        self.up2 = nn.ConvTranspose2d(c3, c2, 2, stride=2, bias=True)
        self.dec2 = nn.Sequential(NAFBlock(c2), NAFBlock(c2))
        self.up1 = nn.ConvTranspose2d(c2, c1, 2, stride=2, bias=True)
        self.dec1 = nn.Sequential(NAFBlock(c1), NAFBlock(c1))
        self.out_conv = nn.Conv2d(c1, 1, 3, padding=1, bias=True)

    def forward(self, x):
        noisy_bayer = x[:, 1:2, :, :] + x[:, 2:3, :, :] + x[:, 3:4, :, :] + x[:, 4:5, :, :]
        f0 = self.intro(x)
        e1 = self.enc1(f0)
        e2 = self.enc2(self.down1(e1))
        m = self.mid(self.down2(e2))
        d2 = self.dec2(self.up2(m) + e2)
        d1 = self.dec1(self.up1(d2) + e1)
        delta = self.out_conv(d1)
        delta_zm = delta - delta.mean(dim=(2, 3), keepdim=True)
        return noisy_bayer + delta_zm


class SpectralTextureLoss(nn.Module):
    def __init__(self):
        super().__init__()

    def _pair_loss(self, pred, target):
        diff = pred - target
        l1 = torch.sqrt(diff * diff + 1e-6).mean()
        g_px = pred[:, :, :, 2:] - pred[:, :, :, :-2]
        g_tx = target[:, :, :, 2:] - target[:, :, :, :-2]
        g_py = pred[:, :, 2:, :] - pred[:, :, :-2, :]
        g_ty = target[:, :, 2:, :] - target[:, :, :-2, :]
        grad_l = torch.abs(g_px - g_tx).mean() + torch.abs(g_py - g_ty).mean()

        # Orez na 240x240 (delitelne 2, 3, 5 -> 100% podpora cuFFT na vsech GPU i CPU)
        p_fft = pred[:, :, :240, :240].float()
        t_fft = target[:, :, :240, :240].float()
        fp = torch.fft.rfft2(p_fft, norm="ortho")
        ft = torch.fft.rfft2(t_fft, norm="ortho")
        fft_l = torch.abs(torch.abs(fp) - torch.abs(ft)).mean()

        d_col = torch.abs(diff[:, :, :, 1:] - diff[:, :, :, :-1]).mean()
        d_row = torch.abs(diff[:, :, 1:, :] - diff[:, :, :-1, :]).mean()
        return l1 + 0.55 * grad_l + 0.14 * fft_l + 0.10 * (d_col + d_row)

    def forward(self, pred, target):
        best = self._pair_loss(pred[:, :, 2:-2, 2:-2], target[:, :, 2:-2, 2:-2])
        for dy, dx in [(-2, 0), (2, 0), (0, -2), (0, 2)]:
            cand = self._pair_loss(
                pred[:, :, 2:-2, 2:-2],
                target[:, :, 2 + dy:target.shape[2] - 2 + dy, 2 + dx:target.shape[3] - 2 + dx],
            )
            best = torch.minimum(best, cand)
        return best


def extract_dark_bank(dark_paths):
    bank = []
    for dp in dark_paths:
        try:
            wb, _, _, iso = extract_bayer_calibrated(dp)
            h, w = wb.shape
            cy, cx = h // 2, w // 2
            sz = min(512, h // 2, w // 2)
            patch = wb[cy - sz:cy + sz, cx - sz:cx + sz].copy()
            patch -= float(np.median(patch))
            row_band = np.mean(patch, axis=1, keepdims=True)
            col_band = np.mean(patch, axis=0, keepdims=True)
            bank.append((iso, patch, row_band, col_band))
        except Exception:
            pass
    return bank


class ProfiCalibrationDataset(Dataset):
    def __init__(self, scene_groups, dark_paths, pdcal, patch_size=256, samples_per_epoch=2600):
        self.patch_size = patch_size
        self.samples_per_epoch = samples_per_epoch
        self.pdcal = pdcal
        self.dark_bank = extract_dark_bank(dark_paths)
        self.pairs = []
        self.clean_bank = []

        for g_idx, grp in enumerate(scene_groups):
            clean_list = grp.get("clean", [])
            noisy_list = grp.get("noisy", [])
            if not clean_list:
                continue
            print(f"[Train] Scena {g_idx + 1}: Skladam {len(clean_list)}x ISO 100 do ultra-cisteho Ground Truth...", flush=True)
            clean_gt, offsets = align_and_stack_clean_burst(clean_list)
            self.clean_bank.append((clean_gt, offsets))

            for np_path in noisy_list:
                try:
                    n_wb, _, _, n_iso = extract_bayer_calibrated(np_path)
                    if n_wb.shape != clean_gt.shape:
                        continue
                    dy, dx = find_even_shift(clean_gt, n_wb)
                    if abs(dy) > 96 or abs(dx) > 96:
                        continue
                    h, w = clean_gt.shape
                    y0c, y1c = max(0, -dy), min(h, h - dy)
                    x0c, x1c = max(0, -dx), min(w, w - dx)
                    c_al = clean_gt[y0c:y1c, x0c:x1c]
                    n_al = n_wb[y0c + dy:y1c + dy, x0c + dx:x1c + dx]
                    n_al, ev_ratio = match_exposure_robust(c_al, n_al)

                    ncc = float(np.corrcoef(c_al[::4, ::4].ravel(), n_al[::4, ::4].ravel())[0, 1])
                    if ncc < 0.85:
                        print(f"[Train] Preskakuji nesouhlasi snimek {os.path.basename(np_path)} (NCC={ncc:.3f})", flush=True)
                        continue
                    self.pairs.append((c_al, n_al, offsets, n_iso))
                    print(f"[Train] OK par: {os.path.basename(np_path)} | ISO={int(n_iso)} | EV_corr={ev_ratio:.2f}x | NCC={ncc:.3f}", flush=True)
                except Exception as e:
                    print(f"[Train] Chyba cteni {np_path}: {e}", flush=True)

    def __len__(self):
        return self.samples_per_epoch

    def __getitem__(self, idx):
        ps = self.patch_size
        use_real = (len(self.pairs) > 0) and (random.random() < 0.78)
        if use_real:
            c_al, n_al, offsets, iso = random.choice(self.pairs)
            h, w = c_al.shape
            for _ in range(10):
                y = (random.randint(16, max(16, h - ps - 16)) // 2) * 2
                x = (random.randint(16, max(16, w - ps - 16)) // 2) * 2
                cp = c_al[y:y + ps, x:x + ps]
                ly, lx = find_even_shift(cp, n_al[y:y + ps, x:x + ps], win_sz=96)
                ly, lx = int(np.clip(ly, -12, 12)), int(np.clip(lx, -12, 12))
                np_p = n_al[y + ly:y + ly + ps, x + lx:x + lx + ps]
                if np_p.shape != (ps, ps):
                    np_p = n_al[y:y + ps, x:x + ps]
                np_p, _ = match_exposure_robust(cp, np_p)
                if float(np.corrcoef(cp.ravel(), np_p.ravel())[0, 1]) >= 0.84:
                    break
        else:
            c_gt, offsets = random.choice(self.clean_bank)
            h, w = c_gt.shape
            y = (random.randint(0, max(0, h - ps)) // 2) * 2
            x = (random.randint(0, max(0, w - ps)) // 2) * 2
            cp = c_gt[y:y + ps, x:x + ps].copy()
            iso = random.choice([1600.0, 3200.0, 6400.0, 12800.0, 25600.0, 51200.0])
            sig = compute_sigma_map_json(cp, offsets, self.pdcal, iso) / 10.0
            np_p = cp + np.random.normal(0.0, sig).astype(np.float32)
            if self.dark_bank:
                _, d_patch, r_band, c_band = min(self.dark_bank, key=lambda d: abs(d[0] - iso))
                dy0 = (random.randint(0, max(0, d_patch.shape[0] - ps)) // 2) * 2
                dx0 = (random.randint(0, max(0, d_patch.shape[1] - ps)) // 2) * 2
                np_p = np_p + 0.65 * d_patch[dy0:dy0 + ps, dx0:dx0 + ps] + 0.35 * (r_band[dy0:dy0 + ps, :1] + c_band[:1, dx0:dx0 + ps])
            np_p = np.clip(np_p, -0.05, 1.5).astype(np.float32)

        k = random.randint(0, 3)
        if k > 0:
            cp, np_p = np.rot90(cp, k).copy(), np.rot90(np_p, k).copy()
        if random.random() < 0.5:
            cp, np_p = np.flip(cp, axis=1).copy(), np.flip(np_p, axis=1).copy()

        sig_map = compute_sigma_map_json(np_p, offsets, self.pdcal, iso)
        inp = build_1x1_wb_input(np_p, offsets, sig_map)
        return torch.from_numpy(inp), torch.from_numpy(cp[None, :, :].astype(np.float32))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--manifest", required=True)
    ap.add_argument("--output", "--out-onnx", dest="out_onnx", required=True)
    ap.add_argument("--pdcal", default="")
    ap.add_argument("--epochs", type=int, default=35)
    ap.add_argument("--batch-size", type=int, default=8)
    ap.add_argument("--cpu", action="store_true")
    args = ap.parse_args()

    pdcal_path = args.pdcal if args.pdcal else os.path.splitext(args.out_onnx)[0] + ".pdcal"
    with open(args.manifest, "r", encoding="utf-8") as f:
        man = json.load(f)

    scenes = man.get("scenes", [])
    if not scenes and "pairs" in man:
        scenes = [{"clean": [p["clean"]], "noisy": [p["noisy"]]} for p in man["pairs"]]
    darks = man.get("darks", [])
    pdcal = load_pdcal_json(pdcal_path)

    use_cuda = (not args.cpu) and torch.cuda.is_available()
    device = torch.device("cuda" if use_cuda else "cpu")
    print(f"PROGRESS 0.03 Preparing multi-shot dataset on {device.type.upper()} ({len(scenes)} scenes, {len(darks)} darks)...", flush=True)

    ds = ProfiCalibrationDataset(scenes, darks, pdcal, patch_size=256, samples_per_epoch=2600 if use_cuda else 900)
    if not ds.clean_bank:
        print("PROGRESS 1.00 Error: No valid calibration scenes.", flush=True)
        sys.exit(1)

    # Micro-batch 2 + 4x gradient accumulation = efektivni batch 8 pri spotrebe jen ~1.2 GB VRAM!
    micro_bs = 2 if use_cuda else 4
    accum_steps = 4 if use_cuda else 1
    dl = DataLoader(ds, batch_size=micro_bs, shuffle=True, num_workers=0, pin_memory=use_cuda)
    model = BayerFullResUNet(base_ch=32).to(device)
    opt = torch.optim.AdamW(model.parameters(), lr=2.4e-4, weight_decay=1e-4)
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, T_max=args.epochs, eta_min=1e-6)
    scaler = torch.amp.GradScaler("cuda", enabled=use_cuda)
    criterion = SpectralTextureLoss()

    last_loss = 0.0
    for ep in range(1, args.epochs + 1):
        model.train()
        tot_loss = 0.0
        steps = 0
        opt.zero_grad(set_to_none=True)
        for b_idx, (inp, tgt) in enumerate(dl):
            inp, tgt = inp.to(device, non_blocking=True), tgt.to(device, non_blocking=True)
            with torch.amp.autocast("cuda", enabled=use_cuda):
                loss = criterion(model(inp), tgt) / accum_steps
            scaler.scale(loss).backward()
            if ((b_idx + 1) % accum_steps == 0) or (b_idx + 1 == len(dl)):
                scaler.unscale_(opt)
                torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
                scaler.step(opt)
                scaler.update()
                opt.zero_grad(set_to_none=True)
            tot_loss += float(loss.item()) * accum_steps
            steps += 1
        sched.step()
        last_loss = tot_loss / max(steps, 1)
        prog = 0.08 + 0.87 * (ep / float(args.epochs))
        print(f"PROGRESS {prog:.3f} AI Training ({device.type.upper()}): Epoch {ep}/{args.epochs} • Loss {last_loss:.4f}", flush=True)

    print("PROGRESS 0.97 Exporting calibrated ONNX model...", flush=True)
    model.eval().cpu()
    torch.onnx.export(
        model, torch.randn(1, 6, 256, 256, dtype=torch.float32), args.out_onnx,
        input_names=["input"], output_names=["output"],
        dynamic_axes={"input": {0: "batch", 2: "height", 3: "width"}, "output": {0: "batch", 2: "height", 3: "width"}},
        opset_version=17,
        dynamo=False,
    )
    print(f"FINAL_SUMMARY {device.type.upper()} • {len(ds.clean_bank)} scenes / {len(ds.pairs)} pairs • loss {last_loss:.4f}", flush=True)
    print("PROGRESS 1.00 Done!", flush=True)

if __name__ == "__main__":
    main()
