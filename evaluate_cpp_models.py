#!/usr/bin/env python3
"""
evaluate_cpp_models.py

Automated evaluation for:
1. st_emnist_cnn: Classification accuracy on inputs 0 to 99
2. facedetect_front (BlazeFace): Mean IoU, Precision, Recall, F1 Score, and mAP on inputs 0 to 99.
"""

import os
import re
import subprocess
import numpy as np

PROJECT_ROOT = os.path.dirname(os.path.abspath(__file__))
NUM_SAMPLES = 100  # 0 to 100 inclusive
NUM_JOBS = 2


# ==============================================================================
# 1. GROUND TRUTH PARSERS
# ==============================================================================

def parse_emnist_label(header_path: str) -> int:
    with open(header_path, "r") as f:
        m = re.search(r'\blabel\s*=\s*(\d+)\s*;', f.read())
        return int(m.group(1)) if m else 0


def parse_facedetect_label(header_path: str) -> np.ndarray:
    with open(header_path, "r") as f:
        content = f.read()

    m_len = re.search(r'label_length\s*=\s*(\d+)\s*;', content)
    if not m_len or int(m_len.group(1)) == 0:
        return np.empty((0, 4), dtype=np.float32)

    m_arr = re.search(r'label\[\d+\]\[5\]\s*=\s*\{([^;]+)\};', content, re.DOTALL)
    if not m_arr:
        return np.empty((0, 4), dtype=np.float32)

    boxes = []
    for r in re.findall(r'\{([^}]+)\}', m_arr.group(1)):
        tokens = re.findall(r'[-+]?0x[0-9a-fA-F]*\.?[0-9a-fA-F]+(?:[pP][-+]?\d+)?[fF]?|[-+]?\d*\.?\d+(?:[eE][-+]?\d+)?', r)
        if len(tokens) >= 5:
            vals = [float.fromhex(t.rstrip("fF")) if "0x" in t or "0X" in t else float(t) for t in tokens[:5]]
            b = vals[1:5]
            if all(v == 0.0 for v in b):
                continue
            scale = 128.0 if max(abs(v) for v in b) > 1.0 else 1.0
            if b[2] < b[0] or b[3] < b[1]:  # [cx, cy, w, h]
                xmin = max(0.0, min(1.0, (b[0] - b[2] / 2.0) / scale))
                ymin = max(0.0, min(1.0, (b[1] - b[3] / 2.0) / scale))
                xmax = max(0.0, min(1.0, (b[0] + b[2] / 2.0) / scale))
                ymax = max(0.0, min(1.0, (b[1] + b[3] / 2.0) / scale))
            else:  # [xmin, ymin, xmax, ymax]
                xmin = max(0.0, min(1.0, b[0] / scale))
                ymin = max(0.0, min(1.0, b[1] / scale))
                xmax = max(0.0, min(1.0, b[2] / scale))
                ymax = max(0.0, min(1.0, b[3] / scale))
            if xmax > xmin and ymax > ymin:
                boxes.append([xmin, ymin, xmax, ymax])

    return np.array(boxes, dtype=np.float32) if boxes else np.empty((0, 4), dtype=np.float32)


# ==============================================================================
# 2. C++ MODEL COMPILATION & EXECUTION
# ==============================================================================

def run_cpp_model(model_dir: str, sample_idx: int) -> np.ndarray:
    setup_path = os.path.join(model_dir, "test_setup_info.h")
    with open(setup_path, "r") as f:
        orig_content = f.read()

    try:
        new_content = re.sub(r'#include\s+"inputs/[^"]+"', f'#include "inputs/input_{sample_idx}.h"', orig_content)
        new_content = re.sub(r'#define\s+INPUT_NUM\s+\d+', f'#define INPUT_NUM {sample_idx}', new_content)
        with open(setup_path, "w") as f:
            f.write(new_content)

        subprocess.run(["make", f"-j{NUM_JOBS}"], cwd=model_dir, capture_output=True, check=True)
        res = subprocess.run(["./run_nn"], cwd=model_dir, capture_output=True, text=True, check=True)

        outputs = []
        for line in (res.stdout + "\n" + res.stderr).splitlines():
            m = re.match(r'^\s*\d+\s+([-+]?\d*\.?\d+(?:[eE][-+]?\d+)?)', line)
            if m:
                outputs.append(float(m.group(1)))
        return np.array(outputs, dtype=np.float32)
    finally:
        with open(setup_path, "w") as f:
            f.write(orig_content)


# ==============================================================================
# 3. BLAZEFACE POST-PROCESSING (SSD ANCHORS, DECODING & NMS)
# ==============================================================================

def get_blazeface_anchors() -> np.ndarray:
    anchors = []
    for y in range(16):
        for x in range(16):
            for _ in range(2):
                anchors.append(((x + 0.5) / 16.0, (y + 0.5) / 16.0))
    for y in range(8):
        for x in range(8):
            for _ in range(6):
                anchors.append(((x + 0.5) / 8.0, (y + 0.5) / 8.0))
    return np.array(anchors, dtype=np.float32)


def decode_and_nms(raw_output: np.ndarray, anchors: np.ndarray, conf_thresh: float = 0.001, iou_thresh: float = 0.5) -> np.ndarray:
    # BlazeFace outputs: stride-8 (512x16 boxes, 512x1 scores), stride-16 (384x1 scores, 384x16 boxes)
    b8 = raw_output[:8192].reshape(512, 16)[:, :4]
    s8 = raw_output[8192:8192 + 512].reshape(512)
    s16 = raw_output[8192 + 512:8192 + 512 + 384].reshape(384)
    b16 = raw_output[8192 + 512 + 384:].reshape(384, 16)[:, :4]

    raw_boxes = np.vstack([b8, b16]) / 128.0
    raw_scores = np.concatenate([s8, s16])

    center = raw_boxes[:, :2] + anchors
    half_size = raw_boxes[:, 2:4] / 2.0
    boxes = np.hstack([center - half_size, center + half_size])
    scores = 1.0 / (1.0 + np.exp(-np.clip(raw_scores, -80.0, 80.0)))

    valid = scores >= conf_thresh
    if not np.any(valid):
        return np.empty((0, 5), dtype=np.float32)

    boxes, scores = boxes[valid], scores[valid]
    order = np.argsort(scores)[::-1]
    keep = []

    while len(order) > 0 and len(keep) < 100:
        idx = order[0]
        keep.append(idx)
        if len(order) == 1:
            break
        bA = boxes[idx]
        bB = boxes[order[1:]]
        ix1 = np.maximum(bA[0], bB[:, 0])
        iy1 = np.maximum(bA[1], bB[:, 1])
        ix2 = np.minimum(bA[2], bB[:, 2])
        iy2 = np.minimum(bA[3], bB[:, 3])
        inter = np.maximum(0.0, ix2 - ix1) * np.maximum(0.0, iy2 - iy1)
        union = (bA[2] - bA[0]) * (bA[3] - bA[1]) + (bB[:, 2] - bB[:, 0]) * (bB[:, 3] - bB[:, 1]) - inter
        ious = inter / np.maximum(union, 1e-16)
        order = order[1:][ious <= iou_thresh]

    return np.hstack([boxes[keep], scores[keep, None]])


# ==============================================================================
# 4. OBJECT DETECTION METRICS (IOU, PRECISION, RECALL, F1, MAP)
# ==============================================================================

def compute_detection_metrics(all_gt_boxes: list, all_pred_boxes: list, iou_thresh: float = 0.5) -> dict:
    gts = [[img, gt[0] * 128, gt[1] * 128, gt[2] * 128, gt[3] * 128] for img, bxs in enumerate(all_gt_boxes) for gt in bxs]
    preds = [[img, p[4], p[0] * 128, p[1] * 128, p[2] * 128, p[3] * 128] for img, bxs in enumerate(all_pred_boxes) for p in bxs]

    npos = len(gts)
    if npos == 0 or len(preds) == 0:
        return {'mean_iou': 0.0, 'precision': 0.0, 'recall': 0.0, 'f1': 0.0, 'map': 0.0}

    preds = sorted(preds, key=lambda d: d[1], reverse=True)
    img_gts = {}
    for g in gts:
        img_gts.setdefault(int(g[0]), []).append(g)

    matched = {img: [False] * len(bxs) for img, bxs in img_gts.items()}
    TP = np.zeros(len(preds))
    FP = np.zeros(len(preds))
    matched_ious = []

    for i, det in enumerate(preds):
        img = int(det[0])
        gt_list = img_gts.get(img, [])
        best_iou, best_gt = 0.0, -1

        for k, gt in enumerate(gt_list):
            ix1, iy1 = max(det[2], gt[1]), max(det[3], gt[2])
            ix2, iy2 = min(det[4], gt[3]), min(det[5], gt[4])
            if ix2 >= ix1 and iy2 >= iy1:
                inter = (ix2 - ix1 + 1.0) * (iy2 - iy1 + 1.0)
                union = (det[4] - det[2] + 1.0) * (det[5] - det[3] + 1.0) + (gt[3] - gt[1] + 1.0) * (gt[4] - gt[2] + 1.0) - inter
                iou = inter / union if union > 0 else 0.0
                if iou > best_iou:
                    best_iou, best_gt = iou, k

        if best_iou >= iou_thresh and best_gt >= 0 and not matched[img][best_gt]:
            TP[i] = 1.0
            matched[img][best_gt] = True
            matched_ious.append(best_iou)
        else:
            FP[i] = 1.0

    acc_TP, acc_FP = np.cumsum(TP), np.cumsum(FP)
    rec = acc_TP / float(npos)
    pre = acc_TP / np.maximum(acc_TP + acc_FP, 1e-16)

    # 101-point COCO mAP
    mrec = np.concatenate(([0.0], rec, [1.0]))
    mpre = np.concatenate(([1.0], pre, [0.0]))
    x_101 = np.linspace(0, 1, 101)
    ap = float(np.trapz(np.interp(x_101, mrec, mpre), x_101))

    # Optimal F1 score point
    x_f1 = np.linspace(0, 1, 1000)
    conf = np.array([d[1] for d in preds])
    irec = np.interp(-x_f1, -conf, rec, left=0)
    ipre = np.interp(-x_f1, -conf, pre, left=1)
    f1_curve = 2 * (ipre * irec) / (ipre + irec + 1e-16)

    # Box filter smoothing (f=0.1)
    nf = round(len(f1_curve) * 0.1 * 2) // 2 + 1
    p = np.ones(nf // 2)
    yp = np.concatenate((p * f1_curve[0], f1_curve, p * f1_curve[-1]), 0)
    smooth_f1 = np.convolve(yp, np.ones(nf) / nf, mode='valid')
    best_idx = smooth_f1.argmax()

    return {
        'mean_iou': float(np.mean(matched_ious)) if matched_ious else 0.0,
        'precision': float(ipre[best_idx]),
        'recall': float(irec[best_idx]),
        'f1': float(f1_curve[best_idx]),
        'map': ap
    }


# ==============================================================================
# 5. MAIN EXECUTION PIPELINE
# ==============================================================================

def main():
    print("=" * 60)
    print(" 1. EVALUATING: st_emnist_cnn (Inputs 0 to 100)")
    print("=" * 60)
    emnist_dir = os.path.join(PROJECT_ROOT, "st_emnist_cnn")
    correct = 0

    for idx in range(NUM_SAMPLES):
        gt = parse_emnist_label(os.path.join(emnist_dir, "inputs", f"input_{idx}.h"))
        raw = run_cpp_model(emnist_dir, idx)
        pred = int(np.argmax(raw))
        if pred == gt:
            correct += 1
        print(f"\r  Sample {idx:3d}/{NUM_SAMPLES - 1} | Accuracy: {correct / (idx + 1) * 100:.2f}%", end="", flush=True)

    print(f"\n\n  -> Final Classification Accuracy: {correct / NUM_SAMPLES * 100:.2f}% ({correct}/{NUM_SAMPLES})")

    print("\n" + "=" * 60)
    print(" 2. EVALUATING: facedetect_front (Inputs 0 to 100)")
    print("=" * 60)
    face_dir = os.path.join(PROJECT_ROOT, "facedetect_front")
    anchors = get_blazeface_anchors()
    all_gts, all_preds = [], []

    for idx in range(NUM_SAMPLES):
        gt_boxes = parse_facedetect_label(os.path.join(face_dir, "inputs", f"input_{idx}.h"))
        raw = run_cpp_model(face_dir, idx)
        preds = decode_and_nms(raw, anchors)
        all_gts.append(gt_boxes)
        all_preds.append(preds)
        print(f"\r  Sample {idx:3d}/{NUM_SAMPLES - 1} evaluated", end="", flush=True)

    m = compute_detection_metrics(all_gts, all_preds)
    print("\n\n  -> Detection Performance Metrics:")
    print(f"     Mean IoU:   {m['mean_iou'] * 100:.2f}%")
    print(f"     Precision:  {m['precision'] * 100:.2f}%")
    print(f"     Recall:     {m['recall'] * 100:.2f}%")
    print(f"     F1 Score:   {m['f1'] * 100:.2f}%")
    print(f"     mAP:        {m['map'] * 100:.2f}%")
    print("=" * 60)


if __name__ == "__main__":
    main()
